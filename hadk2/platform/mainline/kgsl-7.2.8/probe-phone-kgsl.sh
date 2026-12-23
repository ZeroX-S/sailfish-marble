#!/bin/sh
# Bring up the vendor GPU interface in an identified physical development session.
set -eu

[ "$#" -eq 3 ] || { printf 'Usage: %s RUN_ID BOOT_ID VERIFIED_BUNDLE\n' "$0" >&2; exit 2; }
run=$1
boot=$2
bundle=$3
busybox=/marble-net/.watchdog/busybox
gpu=3d00000.gpu

fail()
{
    printf 'marble_kgsl_phone=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$(id -u)" = 0 ] &&
    [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] &&
    [ "$(cat /marble-net/mainline-identity)" = "$run physical marble" ] &&
    [ -f /marble-net/session-kept ] && [ "$(uname -r)" = 7.2.8 ] &&
    [ "$(findmnt -nr -o FSTYPE --target "$bundle")" = tmpfs ] ||
    fail unexpected-boot
sidecar_device=
case "$(findmnt -nr -o FSTYPE --target /)" in
    tmpfs) ;;
    ext4)
        [ -s /marble-net/sidecar-root ] || fail unexpected-boot
        case "$(findmnt -nr -o SOURCE --target /)" in /dev/loop[0-9]*) ;; *) fail unexpected-boot ;; esac
        sidecar_device=$(findmnt -nr -o MAJ:MIN --target /)
        [ "$(findmnt -nr -o MAJ:MIN --target /lib)" = "$sidecar_device" ] ||
            fail unexpected-firmware-mount
        ;;
    *) fail unexpected-boot ;;
esac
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
if [ -n "$sidecar_device" ]; then
    if [ ! -e /lib/firmware ] && [ ! -L /lib/firmware ]; then
        mkdir -m 0755 -- /lib/firmware || fail create-firmware-directory
    fi
    [ -d /lib/firmware ] && [ "$(findmnt -nr -o MAJ:MIN --target /lib/firmware)" = "$sidecar_device" ] ||
        fail unexpected-firmware-mount
fi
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
    "$busybox" timeout -k 2 20 "$busybox" insmod "$bundle/msm_kgsl.ko" || fail module-load
fi
attempt=0
while [ ! -r /sys/class/kgsl/kgsl-3d0/dev ] || [ ! -c /dev/kgsl-3d0 ]; do
    [ "$attempt" -lt 12 ] || fail gpu-device-missing
    attempt=$((attempt + 1))
    sleep 1
done
[ "$(readlink -f "/sys/bus/platform/devices/$gpu/driver")" = /sys/bus/platform/drivers/kgsl-3d ] ||
    fail gpu-driver-binding
device=$(cat /sys/class/kgsl/kgsl-3d0/dev)
case "$device" in *[!0-9:]*|:*|*:) fail invalid-kgsl-device ;; esac
[ "$(stat -Lc '%t:%T' /dev/kgsl-3d0)" = "$(printf '%x:%x' "${device%:*}" "${device#*:}")" ] ||
    fail gpu-device-mismatch
printf 'marble_kgsl_bound=ready|driver=kgsl-3d|device=/dev/kgsl-3d0|major_minor=%s\n' "$device"
"$busybox" timeout -k 2 20 "$bundle/probe-device" || fail device-ioctl
