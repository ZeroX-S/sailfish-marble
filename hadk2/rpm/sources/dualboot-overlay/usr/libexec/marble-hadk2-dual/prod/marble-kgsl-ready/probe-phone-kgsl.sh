#!/bin/sh
# Bring up the vendor GPU interface in an identified physical development session.
set -eu

[ "$#" -eq 3 ] || { printf 'Usage: %s RUN_ID BOOT_ID VERIFIED_BUNDLE\n' "$0" >&2; exit 2; }
run=$1
boot=$2
bundle=$3
busybox=/usr/libexec/marble-official/busybox
gpu=3d00000.gpu

fail()
{
    printf 'marble_kgsl_phone=blocked|reason=%s\n' "$1" >&2
    printf '<3>marble_kgsl_phone=blocked|reason=%s\n' "$1" 2>/dev/null > /dev/kmsg || :
    exit 1
}

[ "$(id -u)" = 0 ] &&
    [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] &&
    [ -f /run/marble-hardware ] &&
    [ "$(uname -r)" = 7.2.8-marble-hadk2 ] &&
    [ "$(findmnt -nr -o FSTYPE --target "$bundle")" = tmpfs ] ||
    fail unexpected-boot
/usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv / root || fail unexpected-boot
root_device=$(findmnt -nr -o MAJ:MIN --target /)
[ -n "$root_device" ] &&
    [ "$(findmnt -nr -o MAJ:MIN --target /lib)" = "$root_device" ] ||
    fail unexpected-firmware-mount
[ "$(cat /sys/module/msm/parameters/skip_gpu)" = Y ] &&
    [ "$(cat /sys/module/msm/parameters/separate_gpu_kms)" = Y ] ||
    fail msm-gpu-conflict

dt=/sys/firmware/devicetree/base/soc@0/gpu@3d00000
tr '\000' '\n' < "$dt/compatible" | grep -Fxq qcom,adreno-gpu-gen7-4-0 ||
    fail kgsl-model
[ "$(od -An -tx1 "$dt/qcom,chipid" | tr -d ' \n')" = 07030002 ] ||
    fail gpu-chip-id
[ "$(tr -d '\000' < "$dt/zap-shader/firmware-name")" = a730_zap.mdt ] ||
    fail zap-firmware-name

(
    cd "$bundle"
    sha256sum -c SHA256SUMS
) || fail bundle-integrity
if [ ! -e /lib/firmware ] && [ ! -L /lib/firmware ]; then
    mkdir -m 0755 -- /lib/firmware || fail create-firmware-directory
fi
[ -d /lib/firmware ] && [ "$(findmnt -nr -o MAJ:MIN --target /lib/firmware)" = "$root_device" ] ||
    fail unexpected-firmware-mount
for source in a730_sqe.fw a730_zap.b00 a730_zap.b01 a730_zap.b02 a730_zap.mdt gmu_gen70000.bin; do
    target=/lib/firmware/$source
    [ ! -L "$target" ] || fail firmware-symlink
    if [ -e "$target" ]; then
        cmp -s "$bundle/firmware/$source" "$target" || fail firmware-mismatch
    else
        install -m 0644 "$bundle/firmware/$source" "$target"
    fi
done

if [ ! -d /sys/module/msm_kgsl ]; then
    "$busybox" timeout -k 2 20 "$busybox" insmod "$bundle/msm_kgsl.ko" ||
        [ -d /sys/module/msm_kgsl ] || fail module-load
fi
attempt=0
until [ -r /sys/class/kgsl/kgsl-3d0/dev ] && [ -c /dev/kgsl-3d0 ] &&
    [ "$(readlink -f "/sys/bus/platform/devices/$gpu/driver")" = /sys/bus/platform/drivers/kgsl-3d ]; do
    [ "$attempt" -lt 12 ] || fail gpu-device-or-binding-not-ready
    attempt=$((attempt + 1))
    sleep 1
done
device=$(cat /sys/class/kgsl/kgsl-3d0/dev)
case "$device" in *[!0-9:]*|:*|*:) fail invalid-kgsl-device ;; esac
[ "$(stat -Lc '%t:%T' /dev/kgsl-3d0)" = "$(printf '%x:%x' "${device%:*}" "${device#*:}")" ] ||
    fail gpu-device-mismatch
printf 'marble_kgsl_bound=ready|driver=kgsl-3d|device=/dev/kgsl-3d0|major_minor=%s\n' "$device"
if ! "$busybox" timeout -k 1 2 /usr/libexec/marble-hadk2-dual/prod/marble-kgsl-ready/wait-gpu-ready.sh; then
    printf '%s\n' 'marble_kgsl_wait=unconfirmed|next=original-probe' >&2
fi
"$busybox" timeout -k 2 20 "$bundle/probe-device" || fail device-ioctl
