#!/bin/bash
# Build the mainline root as an image file for the existing userdata filesystem.
set -euo pipefail
export LC_ALL=C

if [[ $# != 2 || $(uname -s) != Linux || $(id -u) != 0 ]]; then
    printf 'Usage (root on Linux): %s VERIFIED_RAM_CPIO_GZ NEW_OUTPUT_DIR\n' "$0" >&2
    exit 2
fi

here=$(cd -- "$(dirname -- "$0")" && pwd -P)
archive=$(realpath -e -- "$1")
output=$(realpath -m -- "$2")
parent=$(dirname -- "$output")
[[ -f $archive && -d $parent && ! -e $output && ! -L $output ]]
archive_sha=$(sha256sum "$archive" | awk '{ print $1 }')
grep -Fxq "$archive_sha android-rootfs.img vendor.img odm.img" "$here/phone-halium-archives.txt"

temporary=$(mktemp -d -- "$parent/.marble-sidecar.XXXXXXXX")
trap 'rm -rf -- "$temporary"' EXIT
root=$temporary/root
bundle=$temporary/bundle
mkdir -- "$root" "$bundle"
gzip -dc "$archive" | (cd "$root" && cpio --quiet --no-absolute-filenames -idmu)
grep -Fxq 'ID=sailfishos' "$root/etc/sailfish-release"
grep -Fxq 'VERSION_ID=5.3.0.26' "$root/etc/sailfish-release"
test -x "$root/usr/lib/systemd/systemd"
(cd "$root/var/lib/lxc/android" && sha256sum -c "$root/etc/marble-halium/images.sha256")

label=marble-mainline
image=$bundle/rootfs.ext4
truncate -s 6G "$image"
chmod 0600 "$image"
mke2fs -q -F -t ext4 -L "$label" -m 0 -E lazy_itable_init=0,lazy_journal_init=0 -d "$root" "$image"
e2fsck -fn "$image"
uuid=$(blkid -p -s UUID -o value "$image")
[[ $(blkid -p -s TYPE -o value "$image") = ext4 && $(blkid -p -s LABEL -o value "$image") = "$label" ]]
image_manifest_sha=$(sha256sum "$root/etc/marble-halium/images.sha256" | awk '{ print $1 }')
printf 'format=ext4\nlabel=%s\nuuid=%s\narchive_sha256=%s\nandroid_manifest_sha256=%s\nimage_bytes=%s\n' \
    "$label" "$uuid" "$archive_sha" "$image_manifest_sha" "$(stat -c %s "$image")" > "$bundle/SOURCE"
(cd "$bundle" && sha256sum rootfs.ext4 SOURCE > SHA256SUMS)
mv -T -- "$bundle" "$output"
printf 'marble_sidecar_image=ready|format=ext4|label=%s|uuid=%s\n' "$label" "$uuid"
