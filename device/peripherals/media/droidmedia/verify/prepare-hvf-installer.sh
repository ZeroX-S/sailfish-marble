#!/bin/sh
# Run in Lima after copying the exact installer payload to installer-bundle.
set -eu
work=/var/lib/marble-hadk/build-droidmedia-v1
source=$work/device/peripherals/media/droidmedia/verify
seed=$work/hvf-codec-root
release=5.10.245-gki-g992742f9cdcc
root=$(mktemp -d "$work/installer-root.XXXXXX")
cp -a --reflink=auto "$seed/." "$root/"
install -m 755 "$source/guest-installer.sh" "$root/usr/libexec/marble-droidmedia/guest-audit"
mkdir -p "$root/worker9a/bundle"
cp -a "$work/installer-bundle/." "$root/worker9a/bundle/"
# The kernel has a real module index in this fixture. Keep all tested
# provider modules and let the installer add the two promoted modules.
moddir=$root/lib/modules/$release
test -L "$moddir"
unlink "$moddir"
mkdir "$moddir"
cp -a "$seed/worker9a/lib/modules/$release/." "$moddir/"
find "$moddir" -type f \( -name videocc-waipio.ko -o -name msm_video.ko \) -exec unlink {} \;
depmod -b "$root" "$release"
install -D -m 644 /var/lib/marble-hadk/build-modem-gnss-v2/ota/vendor/firmware/vpu20_4v.mbn \
    "$root/mnt/marble-hal/vendor/firmware/vpu20_4v.mbn"
image=$(mktemp "$work/hvf-installer.XXXXXX")
truncate -s 2400M "$image"
mkfs.ext4 -q -F -d "$root" "$image"
chmod 644 "$image"
mv "$image" "$work/hvf-installer.img"
printf 'hvf_installer_root=%s\n' "$root"
