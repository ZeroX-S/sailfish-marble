#!/bin/sh
set -eu

test "$#" -eq 1
test "$(id -u)" -eq 0
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
grep -Fxq ID=sailfishos /etc/sailfish-release
hal=${MARBLE_HAL_ROOT:?run through the verified HAL storage probe}
bb=/usr/local/libexec/marble-netboot/busybox

for partition in system vendor system_ext; do
    awk -v point="$hal/$partition" '$2 == point && $3 == "ext4" && $4 ~ /(^|,)ro(,|$)/ { found=1 } END { exit !found }' /proc/mounts
done
system=$hal/system/system
[ -r "$system/build.prop" ] || system=$hal/system
test -s "$system/build.prop"
test -s "$hal/system_ext/bin/hwservicemanager"
for file in "$system/build.prop" "$hal/system_ext/bin/hwservicemanager"; do
    before=$(sha256sum "$file")
    test "$before" = "$(sha256sum "$file")"
done
printf 'marble_base_ufs_read=ready|verified_mounts=3|mode=read-only\n'

scope=$(mktemp -d /run/marble-storage-io.XXXXXX)
image=$scope/scratch.ext4
point=$scope/mount
expected=$scope/source
mounted=
cleanup()
{
    if [ -n "$mounted" ]; then umount "$point" || return 1; fi
    for file in "$image" "$expected"; do [ ! -e "$file" ] || "$bb" unlink "$file"; done
    rmdir "$point" "$scope"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
mkdir "$point"
dd if=/dev/zero of="$image" bs=1M count=16 2>/dev/null
test -f "$image"
mkfs.ext4 -q -F "$image"
dd if=/dev/urandom of="$expected" bs=1M count=1 2>/dev/null

mount -t ext4 -o loop,nosuid,nodev,noexec "$image" "$point"
mounted=1
dd if="$expected" of="$point/payload" bs=1M conv=fsync 2>/dev/null
umount "$point"
mounted=
mount -t ext4 -o loop,ro,noload,nosuid,nodev,noexec "$image" "$point"
mounted=1
cmp "$expected" "$point/payload"
test "$(wc -c < "$point/payload")" -eq 1048576
umount "$point"
mounted=
printf 'marble_base_ext4_io=ready|bytes=1048576|verified_after_remount=1|backing=ram\n'
