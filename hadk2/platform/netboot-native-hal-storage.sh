#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
root=/mnt/marble-hal
expected=41f338ba0dff9751d5df2e401f83f7828d1dd7c4a7f67750de3bf34eb2f55bb0
system=marble-ota-system-b
vendor=marble-ota-vendor-b
system_ext=marble-ota-system-ext-b
system_created=
vendor_created=
system_ext_created=
system_mounted=
vendor_mounted=
system_ext_mounted=
mount_system_ext=

if [ "${1:-}" = --system-ext ]; then
    mount_system_ext=yes
    shift
fi
if [ "$#" -gt 0 ]; then
    [ -n "$mount_system_ext" ] && [ "$1" = -- ] && [ "$#" -gt 1 ] || exit 2
    shift
fi

blocked()
{
    printf 'marble_hal_storage=blocked|reason=%s\n' "$1"
    exit 1
}

cleanup()
{
    if [ -n "$system_ext_mounted" ]; then "$bb" umount "$root/system_ext" || :; fi
    if [ -n "$vendor_mounted" ]; then "$bb" umount "$root/vendor" || :; fi
    if [ -n "$system_mounted" ]; then "$bb" umount "$root/system" || :; fi
    if [ -n "$system_ext_created" ]; then dmsetup remove --noudevsync "$system_ext" || :; fi
    if [ -n "$vendor_created" ]; then dmsetup remove --noudevsync "$vendor" || :; fi
    if [ -n "$system_created" ]; then dmsetup remove --noudevsync "$system" || :; fi
}
trap cleanup EXIT
trap 'exit 1' INT TERM

grep -Eq '^androidboot\.slot_suffix[[:space:]]*=[[:space:]]*"_b"[[:space:]]*$' /proc/bootconfig ||
    blocked unexpected-slot
grep -Fqx PARTNAME=super /sys/class/block/sda32/uevent || blocked unexpected-super
IFS=: read -r major minor < /sys/class/block/sda32/dev
[ -b /dev/sda32 ] || "$bb" mknod /dev/sda32 b "$major" "$minor"
[ "$(stat -Lc '%t:%T' /dev/sda32)" = "$(printf '%x:%x' "$major" "$minor")" ] ||
    blocked unexpected-super-node
actual=$("$bb" dd if=/dev/sda32 bs=1048576 count=2 2>/dev/null | "$bb" sha256sum)
[ "${actual%% *}" = "$expected" ] || blocked changed-super-metadata

mkdir -p /dev/mapper "$root/system" "$root/vendor"
if [ ! -c /dev/mapper/control ]; then
    minor=$(awk '$2 == "device-mapper" {print $1}' /proc/misc)
    [ -n "$minor" ] || blocked missing-device-mapper
    "$bb" mknod /dev/mapper/control c 10 "$minor"
fi

create_node()
{
    name=$1
    sectors=$2
    offset=$3
    dmsetup create --noudevsync --readonly --table "0 $sectors linear /dev/sda32 $offset" "$name" || return 1
    case "$name" in
        "$system") system_created=yes ;;
        "$vendor") vendor_created=yes ;;
        "$system_ext") system_ext_created=yes ;;
    esac
    for item in /sys/class/block/dm-*/dm/name; do
        [ -r "$item" ] || continue
        IFS= read -r label < "$item"
        if [ "$label" = "$name" ]; then
            IFS=: read -r major minor < "${item%/dm/name}/dev"
            node="/dev/mapper/$name"
            if [ -b "$node" ] && [ "$(stat -Lc '%t:%T' "$node")" != "$(printf '%x:%x' "$major" "$minor")" ]; then
                "$bb" unlink "$node" || return 1
            fi
            [ -b "$node" ] || "$bb" mknod "$node" b "$major" "$minor" || return 1
            [ "$(stat -Lc '%t:%T' "$node")" = "$(printf '%x:%x' "$major" "$minor")" ]
            return "$?"
        fi
    done
    return 1
}

create_node "$system" 2181928 3345408 || blocked create-system-map
create_node "$vendor" 4018448 6593536 || blocked create-vendor-map
"$bb" mount -t ext4 -o ro,noload "/dev/mapper/$system" "$root/system" || blocked mount-system
system_mounted=yes
"$bb" mount -t ext4 -o ro,noload "/dev/mapper/$vendor" "$root/vendor" || blocked mount-vendor
vendor_mounted=yes
if [ ! -s "$root/system/system/build.prop" ] && [ ! -s "$root/system/build.prop" ]; then
    blocked missing-system-build
fi
test -d "$root/vendor/etc/vintf" || blocked missing-vendor-manifests
grep -Rq 'android.hardware.graphics.composer' "$root/vendor/etc/vintf" || blocked missing-composer-manifest
grep -R -l 'android.hardware.graphics.composer' "$root/vendor/etc/vintf" | head -n 5
printf '%s\n' 'marble_hal_storage=ready|slot=b|system=read-only|vendor=read-only'

if [ -n "$mount_system_ext" ]; then
    mkdir -p "$root/system_ext"
    create_node "$system_ext" 1065040 5527552 || blocked create-system-ext-map
    "$bb" mount -t ext4 -o ro,noload "/dev/mapper/$system_ext" "$root/system_ext" || blocked mount-system-ext
    system_ext_mounted=yes
    test -x "$root/system_ext/bin/hwservicemanager" || blocked missing-hwservicemanager
    printf '%s\n' 'marble_hal_storage_system_ext=ready|slot=b|mode=read-only'
fi

if [ -d /marble-gpu ]; then
    mkdir -p /lib/firmware
    for directory in "$root/vendor/firmware" "$root/vendor/firmware/qcom"; do
        for firmware in "$directory"/a730_sqe.fw "$directory"/gmu_gen70000.bin \
            "$directory"/c500_gmu.bin "$directory"/a730_zap.*; do
            [ -r "$firmware" ] || continue
            name=${firmware##*/}
            [ -e "/lib/firmware/$name" ] || install -m 0644 "$firmware" "/lib/firmware/$name"
            printf 'marble_gpu_firmware=%s|source=slot-b-vendor\n' "$name"
        done
    done
fi

if [ "$#" -gt 0 ]; then
    MARBLE_HAL_ROOT="$root" "$@"
fi
