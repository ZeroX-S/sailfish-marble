#!/bin/sh
# From the workspace's staged source tree inside Lima.
set -eu
[ "$#" -eq 2 ] || { echo "usage: sudo $0 FIXTURE_BUILD_DIR CAMERA_FIXTURE_ROOT" >&2; exit 2; }
base=/var/lib/marble-hadk
work=$base/build-droidmedia-v1
source=$work/device/peripherals/media/droidmedia
fixture=$(realpath "$1")
baseline=$(realpath "$2")
case $fixture in "$work"/fixture-*) ;; *) exit 2 ;; esac
release=5.10.245-gki-g992742f9cdcc
headers=$base/android/external/droidmedia

[ "$(id -u)" -eq 0 ]
[ -s "$fixture/verification.txt" ]
[ -x "$baseline/fixture-session" ]
[ -f "$baseline/etc/os-release" ]
(cd "$fixture/out" && sha256sum -c SHA256SUMS)
root=$(mktemp -d "$work/hvf-root.XXXXXX")
cp -a --reflink=auto "$baseline/." "$root/"
install -d "$root/usr/libexec/marble-droidmedia" "$root/worker9a/abi"

cc -std=gnu11 -O2 -Wall -Wextra -Werror "$source/verify/ipc-audit.c" \
    -o "$root/usr/bin/worker9a-ipc-audit"
cc -std=gnu11 -O2 -Wall -Wextra -Werror "$source/verify/avcodec-inventory.c" \
    -ldl -o "$root/usr/bin/worker9a-avcodec-inventory"
cc -std=gnu11 -O2 -Wall -Wextra -Werror -Wno-missing-field-initializers -I"$source/vidc" \
    "$source/vidc/vidc.c" "$source/vidc/dmabuf.c" "$source/verify/vidc-mock.c" \
    -o "$root/usr/bin/worker9a-vidc-mock"
cc -std=gnu11 -O2 -Wall -Wextra -Werror -fPIC -shared -I"$headers" \
    "$source/abi/unavailable-camera.c" -Wl,-z,defs,-soname,libdroidmedia.so \
    -o "$root/worker9a/abi/libdroidmedia.so"
cc -std=gnu11 -O2 -Wall -Wextra -Werror -fPIC -shared "$source/abi/hybris-loader.c" -pthread -ldl \
    -Wl,-z,defs,-soname,libhybris-common.so.1 '-Wl,-rpath,$ORIGIN' \
    -o "$root/worker9a/abi/libhybris-common.so.1"
cc -std=gnu11 -O2 -Wall -Wextra -Werror -I"$headers" "$source/verify/abi-audit.c" -ldl \
    '-Wl,-rpath,$ORIGIN' -o "$root/worker9a/abi/abi-audit"

install "$root/usr/bin/worker9a-ipc-audit" "$root/usr/libexec/marble-droidmedia/ipc-audit"
install -m 755 "$source/verify/guest-audit.sh" "$root/usr/libexec/marble-droidmedia/guest-audit"
install -m 644 "$source/verify/worker9a-ipc-audit.desktop" "$root/usr/share/applications/"
install -m 644 "$source/verify/worker9a-ipc-audit.service" \
    "$work"/systemd/marble-droidmedia/marble-droidmedia-ipc-audit* "$root/etc/systemd/system/"

module_dir="$root/worker9a/lib/modules/$release"
mkdir -p "$module_dir"
cp -a "$work/fixture-providers/." "$module_dir/"
install "$fixture/out/videocc-waipio.ko" "$fixture/out/msm_video.ko" "$module_dir/extra/marble/"
depmod -b "$root/worker9a" "$release"
touch "$root/worker9a/check-camera"
(
    cd "$root"
    find marble-gpu -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
    sha256sum usr/lib64/libEGL.so.1
) > "$root/worker9a/graphics.sha256"
(
    cd "$root"
    { find marble-gpu -type l | LC_ALL=C sort; printf '%s\n' usr/lib64/libEGL.so.1; } |
        while IFS= read -r path; do printf '%s %s\n' "$path" "$(readlink "$path")"; done
) > "$root/worker9a/graphics-links.txt"

image=$(mktemp "$work/hvf-image.XXXXXX")
truncate -s 2400M "$image"
mkfs.ext4 -q -F -d "$root" "$image"
chmod 644 "$image"
mv "$image" "$work/hvf-audit.img"
printf 'hvf_audit_image=%s|disposable_root=%s\n' "$work/hvf-audit.img" "$root"
