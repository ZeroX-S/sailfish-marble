#!/bin/sh
set -eu
test "$#" -eq 1
test "$(id -u)" = 0
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
test "$(uname -r)" = 5.10.245-gki-g992742f9cdcc
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release
for unit in marble-hal-mounts marble-sscrpcd sensorfwd; do systemctl is-active --quiet "$unit.service"; done
for mod in camera msm_mmrm camcc_waipio qcom_dma_heaps synx_driver qcom_ipc_lite qcom_i2c_pmic qcom_pm8008_regulator wl2866d_ldo; do
    test -d "/sys/module/$mod"
done
hal=${MARBLE_HAL_ROOT:-/mnt/marble-hal}
test "$hal" = /mnt/marble-hal
for part in vendor system system_ext; do
    awk -v dir="$hal/$part" '$2 == dir && $4 ~ /(^|,)ro(,|$)/ { ok=1 } END { exit !ok }' /proc/mounts
done
dir=$(CDPATH= cd "$(dirname "$0")" && pwd)
(cd "$hal/vendor" && sha256sum -c "$dir/vendor.sha256" >/dev/null)
test -d /dev/dma_heap
# The CPU-readable QTI allocation uses the normal system heap.
test -c /dev/dma_heap/qcom,system
sysdev=$(cat /sys/class/dma_heap/qcom,system/dev)
set -- $(stat -Lc '%t %T' /dev/dma_heap/qcom,system)
test "$(printf '%d:%d' "0x$1" "0x$2")" = "$sysdev"
slpi=
for rp in /sys/class/remoteproc/remoteproc*; do
    [ -r "$rp/name" ] || continue
    name=$(cat "$rp/name")
    state=$(cat "$rp/state")
    printf 'remoteproc=%s|name=%s|state=%s\n' "${rp##*/}" "$name" "$state"
    case $name in *slpi*|*SLPI*) test "$state" = running; slpi=yes ;; esac
done
test "$slpi" = yes
test -e /sys/firmware/devicetree/base/soc/qcom,cam-icp/icp_use_pil
printf 'marble_camera_preflight=ready|firmware=slot-b|allocator=slot-b|mmrm=loaded\n'
