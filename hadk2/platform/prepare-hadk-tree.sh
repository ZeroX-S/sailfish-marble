#!/usr/bin/env bash
set -euo pipefail

tree=$(realpath -m "$1")
inputs=$(realpath "$2")
phase=${3:-seed}
[[ "$phase" == seed || "$phase" == fetch || "$phase" == checkout || "$phase" == sync ]]
[[ $(id -u) != 0 ]]

cd "$inputs"
printf '%s  %s\n' 05f571deafd6ed6da0d20fa707dde29aa5624dbf35553d697a40dbdd4c8d178a repo | sha256sum -c
repo=(python3 "$inputs/repo")
mkdir -p "$tree"
cd "$tree"

if [[ ! -d .repo/manifests.git ]]; then
    "${repo[@]}" init --manifest-url=https://github.com/mer-hybris/android.git \
        --manifest-branch=hybris-22.2 --repo-url=https://github.com/GerritCodeReview/git-repo.git \
        --partial-clone --clone-filter=blob:none --depth=1 --no-clone-bundle
fi
revision=$(git -C .repo/manifests rev-parse HEAD)
[[ "$revision" == 4a43daf7abbd3913efb45b8b8772f8549d074f25 ]]
install -D -m 0644 "$inputs/local-manifest.xml" .repo/local_manifests/marble.xml
"${repo[@]}" manifest -o .repo/marble-resolved.xml

if [[ -d .repo/projects ]]; then
    while IFS= read -r -d '' gitdir; do
        if [[ -f "$gitdir/config" && -d "$gitdir/objects" && ! -e "$gitdir/HEAD" && ! -L "$gitdir/HEAD" ]]; then
            printf 'ref: refs/heads/repo-recovery\n' > "$gitdir/HEAD"
            printf 'Recovered interrupted checkout metadata at %s\n' "$gitdir"
        fi
    done < <(find .repo/projects -type d -name '*.git' -print0)
fi

sync=(sync -c --no-interleaved --jobs-checkout=3 --optimized-fetch --retry-fetches=3 --no-tags --no-manifest-update)
case "$phase" in
seed)
    "${repo[@]}" "${sync[@]}" --jobs-network=1 build/make build/soong build/blueprint bionic \
        device/xiaomi/marble device/xiaomi/sm8450-common hardware/xiaomi \
        hybris/hybris-boot hybris/mer-kernel-check hybris-patches external/droidmedia
    ;;
fetch)
    "${repo[@]}" "${sync[@]}" --jobs-network=6 --network-only
    ;;
checkout)
    "${repo[@]}" "${sync[@]}" --local-only
    ;;
sync)
    "${repo[@]}" "${sync[@]}" --jobs-network=6 --network-only
    "${repo[@]}" "${sync[@]}" --local-only
    ;;
esac
