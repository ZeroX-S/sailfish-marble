#!/bin/bash
# Add the pinned official UX packages to the verified mainline RAM root.
set -euo pipefail
export LC_ALL=C

if [[ $# != 3 || $(uname -s) != Linux || $(uname -m) != aarch64 || $(id -u) != 0 ]]; then
    printf 'Usage (root on ARM64 Linux): %s STOCK_ODM_CPIO_GZ OFFICIAL_USERLAND_DIR NEW_OUTPUT_DIR\n' "$0" >&2
    exit 2
fi

stock=$(realpath -e -- "$1")
userland=$(realpath -e -- "$2")
output=$(realpath -m -- "$3")
parent=$(dirname -- "$output")
source_dir=$(cd -- "$(dirname -- "$0")" && pwd -P)
archives=$source_dir/../../mainline/phone-halium-archives.txt
[[ -d $parent && ! -e $output && ! -L $output ]]
stock_digest=$(sha256sum "$stock" | awk '{ print $1 }')
grep -Fxq "$stock_digest android-rootfs.img vendor.img odm.img" "$archives"

staging=$(mktemp -d -- "$parent/.marble-mainline-userland.XXXXXXXX")
trap 'rm -rf -- "$staging"' EXIT
root=$staging/root
bundle=$staging/bundle
mkdir -- "$root" "$bundle"
gzip -dc "$stock" | (cd "$root" && cpio --quiet --no-absolute-filenames -idmu)
grep -Fxq 'ID=sailfishos' "$root/etc/sailfish-release"
grep -Fxq 'VERSION_ID=5.3.0.26' "$root/etc/sailfish-release"

images=$root/var/lib/lxc/android
image_manifest=$root/etc/marble-halium/images.sha256
cp -- "$image_manifest" "$bundle/android-images.sha256"
[[ $(awk '{print $2}' "$image_manifest" | sort) = $'android-rootfs.img\nodm.img\nvendor.img' ]]
(cd "$images" && sha256sum -c "$image_manifest")

rpm_format='%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\n'
inventory()
{
    chroot "$root" /usr/bin/rpm -qa --qf "$rpm_format" | sort
}
inventory > "$bundle/baseline-installed.tsv"
[[ $(wc -l < "$bundle/baseline-installed.tsv") -eq 476 ]]
chroot "$root" /usr/bin/rpm -q droid-config-halium-marble-0.1-5.noarch

lock=$userland/SHA256SUMS.userland-rpms
(cd "$userland/rpms" && sha256sum --strict -c "$lock") > "$bundle/rpm-hashes.log"
rpmdir=/var/tmp/marble-mainline-userland-rpms
mkdir -- "$root$rpmdir"
packages=()
query_paths=()
while read -r digest filename; do
    [[ $digest =~ ^[0-9a-f]{64}$ && $filename == "${filename##*/}" && $filename == *.rpm ]]
    install -m 0644 -- "$userland/rpms/$filename" "$root$rpmdir/$filename"
    packages+=("$rpmdir/$filename")
    query_paths+=("$root$rpmdir/$filename")
done < "$lock"
[[ ${#packages[@]} -eq 244 ]]
rpm -qp --qf "$rpm_format" "${query_paths[@]}" > "$bundle/added.tsv" 2> "$bundle/rpm-query.log"
sort -o "$bundle/added.tsv" "$bundle/added.tsv"
cat "$bundle/baseline-installed.tsv" "$bundle/added.tsv" | sort > "$staging/expected.tsv"

SYSTEMD_OFFLINE=1 chroot "$root" /usr/bin/rpm -ivh --test "${packages[@]}" 2>&1 | tee "$bundle/install-test.log"
SYSTEMD_OFFLINE=1 chroot "$root" /usr/bin/rpm -ivh "${packages[@]}" 2>&1 | tee "$bundle/install.log"
inventory > "$bundle/installed.tsv"
cmp "$staging/expected.tsv" "$bundle/installed.tsv"
rm -r -- "$root$rpmdir"
cmp "$image_manifest" "$bundle/android-images.sha256"
(cd "$images" && sha256sum -c "$image_manifest")

(cd "$root" && find . -print0 | sort -z | cpio --quiet --null -o --format=newc) > "$staging/root.cpio"
expanded=$(stat -c %s "$staging/root.cpio")
gzip -n -1 < "$staging/root.cpio" > "$bundle/rootfs.cpio.gz"
bytes=$(stat -c %s "$bundle/rootfs.cpio.gz")
mib=$((1024 * 1024))
(( bytes > 0 && bytes <= 2560 * mib && expanded > 0 && expanded <= 5120 * mib ))
required_mib=$(((bytes + mib - 1) / mib + (expanded + mib - 1) / mib + 706))
printf 'stock_archive_sha256=%s\narchive_bytes=%s\nexpanded_bytes=%s\nrequired_ram_mib=%s\npackages=720\n' \
    "$stock_digest" "$bytes" "$expanded" "$required_mib" > "$bundle/SOURCE"
cp -- "$lock" "$bundle/SHA256SUMS.userland-rpms"
(cd "$bundle" && sha256sum rootfs.cpio.gz SOURCE installed.tsv added.tsv android-images.sha256 > SHA256SUMS)
mv -T -- "$bundle" "$output"
printf 'marble_mainline_userland_root=ready|packages=720|app_rpms=244|android_images=verified|ram_mib=%s\n' "$required_mib"
