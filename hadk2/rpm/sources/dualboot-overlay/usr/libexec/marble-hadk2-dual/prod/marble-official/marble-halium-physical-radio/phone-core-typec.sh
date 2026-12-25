#!/bin/sh
# Start the firmware and kernel dependencies for the physical Type-C port.
set -eu
export LC_ALL=C

fail()
{
    printf 'marble_typec_kernel=blocked|reason=%s\n' "$1" >&2
    exit 1
}

boot_preparation=no
if [ "${1:-}" = --sidecar-boot ]; then
    boot_preparation=yes
    shift
fi
[ "$#" -eq 3 ] || { printf 'Usage: %s [--sidecar-boot] BOOT_ID ADSP_BUNDLE MODULE_BUNDLE\n' "$0" >&2; exit 2; }
boot=$1
adsp=$2
modules=$3
bb=/usr/libexec/marble-official/busybox

[ "$(id -u):$(uname -r)" = 0:7.2.8-marble-hadk2 ] &&
    [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] &&
    [ -f /run/marble-hardware ] || fail development-session
test -f /run/marble-hardware
[ -f /run/marble-hardware ] || fail board
root_device=
case "$(findmnt -nr -o FSTYPE --target /)" in
    tmpfs) [ "$boot_preparation" = no ] || fail sidecar-required ;;
    ext4)
        [ -f /run/marble-hardware ] || fail development-session
        /usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv / root
        root_device=$(findmnt -nr -o MAJ:MIN --target /)
        [ -n "$root_device" ] || fail development-session
        ;;
    *) fail development-session ;;
esac
for source in "$adsp" "$modules"; do
    [ "$(findmnt -nr -o FSTYPE --target "$source")" = tmpfs ] || fail non-ram-bundle
done
(cd "$adsp"; sha256sum -c ADSP-SHA256SUMS)
(cd "$modules"; sha256sum -c SHA256SUMS)

check_usb()
{
    test -e /sys/class/udc/a600000.usb
}
check_usb || fail usb-control
firmware=$(readlink -f /lib/firmware)
case "$firmware" in /lib/firmware|/usr/lib/firmware) ;; *) fail firmware-path ;; esac
private_firmware_path()
{
    if [ -n "$root_device" ]; then
        [ "$(findmnt -nr -o MAJ:MIN --target "$1")" = "$root_device" ]
    else
        [ "$(findmnt -nr -o FSTYPE --target "$1")" = tmpfs ]
    fi
}
private_firmware_path "$firmware" || fail firmware-mount
while read -r _ source; do
    case "$source" in
        lib/firmware/qcom/sm8475/xiaomi/marble/adsp2.mdt|lib/firmware/qcom/sm8475/xiaomi/marble/adsp2.b[0-9][0-9]|\
        lib/firmware/qcom/sm8475/xiaomi/marble/adspr.jsn|lib/firmware/qcom/sm8475/xiaomi/marble/adspua.jsn) ;;
        *) fail unexpected-firmware ;;
    esac
    target=$firmware/${source#lib/firmware/}
    [ -f "$adsp/$source" ] && [ ! -L "$adsp/$source" ] && [ ! -L "$target" ] || fail firmware-link
    parent=${target%/*}
    while [ ! -e "$parent" ]; do parent=${parent%/*}; done
    [ "$(readlink -f "$parent")" = "$parent" ] &&
        private_firmware_path "$parent" || fail firmware-target
    if [ -e "$target" ]; then
        cmp -s "$adsp/$source" "$target" || fail firmware-conflict
    else
        install -D -m 0644 "$adsp/$source" "$target"
    fi
done < "$adsp/ADSP-SHA256SUMS"

while read -r module; do
    case "$module" in
        qrtr.ko|qrtr-smd.ko|qmi_helpers.ko|qcom_pdr_msg.ko|qcom_pd_mapper.ko|qcom_glink_smem.ko|\
        qcom_common.ko|qcom_sysmon.ko|qcom_q6v5.ko|qcom_pil_info.ko|qcom_q6v5_pas.ko) ;;
        *) fail unexpected-module ;;
    esac
    check_usb || fail usb-control-during-start
    name=$(printf '%s' "${module%.ko}" | tr '-' '_')
    [ ! -d "/sys/module/$name" ] || continue
    image="$modules/$module"
    if [ "$module" = qcom_glink_smem.ko ]; then
        # Wave A7: load verified patched qcom_glink_smem.ko (modem GLINK s2idle wakeup hold).
        image=/lib/modules/7.2.8-marble-hadk2/marble-overrides/qcom_glink_smem.ko
        expected_sha=d3d666ac9e5dcc2a88ebf97ef783c396b43475878fdb1e9838ac2848470896e7
        [ -f "$image" ] || fail "missing-hadk2-override-$name"
        actual_sha=$("$bb" sha256sum "$image")
        actual_sha=${actual_sha%% *}
        [ "$actual_sha" = "$expected_sha" ] || fail "digest-mismatch-$name"
    fi
    "$bb" timeout -k 2 12 "$bb" insmod "$image" || fail "module-$name"
done < "$modules/modules.load"

attempt=0
port=/sys/class/typec/port0
until [ -r "$port/power_role" ] && [ -r "$port/data_role" ]; do
    [ "$attempt" -lt 12 ] || fail no-physical-typec-port
    check_usb || fail usb-control-during-port-probe
    attempt=$((attempt + 1))
    sleep 1
done
check_usb || fail usb-control-after-port-probe
printf 'marble_typec_kernel=ready|name=port0|power_role=%s|data_role=%s|boot_id=%s\n' \
    "$(cat "$port/power_role")" "$(cat "$port/data_role")" "$boot"
