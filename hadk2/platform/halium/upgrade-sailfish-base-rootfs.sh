#!/bin/bash
# Apply the official versioned RPM delta only to a fresh copy of the candidate.
set -euo pipefail

if [[ $# != 4 || $(uname -s) != Linux || $(uname -m) != aarch64 || $(id -u) != 0 ]]; then
    echo "usage (root on ARM64 Linux): $0 BASE_ROOT STAGED_UPGRADES TARGET_RELEASE NEW_OUTPUT_DIRECTORY" >&2
    exit 2
fi

base=$(realpath -e -- "$1")
updates=$(realpath -e -- "$2")
release=$3
output=$(realpath -m -- "$4")
parent=$(dirname -- "$output")
[[ "$base" != / && "$output" != "$base" && "$output" != "$base/"* ]]
[[ -d "$parent" && ! -e "$output" && ! -L "$output" ]]
[[ "$release" =~ ^[0-9]+(\.[0-9]+){3}$ ]]
grep -qx 'ID=sailfishos' "$base/etc/sailfish-release"

inventory()
{
    chroot "$1" /usr/bin/rpm -qa --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\n' |
        LC_ALL=C sort
}
inventory "$base" | cmp - "$updates/baseline-installed.tsv"
(cd "$updates/rpms" && sha256sum --strict -c "$updates/SHA256SUMS.rpms")

staging=$(mktemp -d -- "$parent/.marble-halium-update.XXXXXX")
trap 'rm -rf -- "$staging"' EXIT
root=$staging/root
pkg_path=/var/tmp/marble-halium-base-update
mkdir -- "$root"
cp -ax -- "$base/." "$root/"
mkdir -- "$root$pkg_path"

packages=()
while read -r digest filename; do
    [[ "$digest" =~ ^[a-f0-9]{64}$ && "$filename" == "${filename##*/}" && "$filename" == *.rpm ]]
    install -m 0644 -- "$updates/rpms/$filename" "$root$pkg_path/$filename"
    packages+=("$pkg_path/$filename")
done < "$updates/SHA256SUMS.rpms"
(( ${#packages[@]} > 0 ))

chroot "$root" /usr/bin/rpm -Uvh --test "${packages[@]}" | tee "$staging/solver.log"
chroot "$root" /usr/bin/rpm -Uvh "${packages[@]}" | tee "$staging/install.log"
inventory "$root" > "$staging/installed.tsv"
cmp "$staging/installed.tsv" "$updates/expected-installed.tsv"
grep -Fxq "VERSION_ID=$release" "$root/etc/sailfish-release"
cp -- "$updates/upgrade-plan.tsv" "$updates/SHA256SUMS.rpms" "$staging/"
rm -r -- "$root$pkg_path"
mv -T -- "$staging" "$output"
trap - EXIT
printf 'marble_halium_software_base=ready|release=%s|upgraded=%s\n' "$release" "${#packages[@]}"
