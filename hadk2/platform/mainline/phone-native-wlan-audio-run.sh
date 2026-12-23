#!/bin/sh
# Publish selected firmware into the active RAM root and probe one native driver stack.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_native_activation=blocked|reason=%s\n' "$1" >&2
    exit 1
}

usage()
{
    printf 'Usage: %s --wlan BUNDLE_DIRECTORY | --audio BUNDLE_DIRECTORY\n' "$0"
}

case "${1:-}:$#" in
    --wlan:2)
        area=wlan
        files=ath11k/WCN6855
        prerequisites='phy-qcom-qmp-pcie pwrseq-qcom-wcn pci-pwrctrl-pwrseq qrtr qrtr-mhi'
        drivers=ath11k_pci
        prerequisite_gate='^marble_native_wlan=(endpoint-unbound|ath11k-bound|interface-ready)$'
        ready_gate='^marble_native_wlan=interface-ready$'
        ;;
    --audio:2)
        area=audio
        files='qcom/sm8475/xiaomi/marble qcom/sm8450'
        prerequisites='qrtr qrtr-smd qcom_pd_mapper qcom_q6v5_pas'
        drivers='soundwire-qcom snd-soc-wcd938x-sdw snd-soc-aw88261 snd-soc-sc8280xp q6prm-clocks q6apm-lpass-dais
                 pinctrl-sm8450-lpass-lpi snd-soc-lpass-rx-macro snd-soc-lpass-tx-macro
                 snd-soc-lpass-wsa-macro snd-soc-lpass-va-macro snd-soc-wcd938x q6apm-dai'
        prerequisite_gate='^marble_native_audio_adsp\|.*\|state=running\|'
        ready_gate='^marble_native_audio=alsa-ready\|'
        ;;
    --help:1|-h:1) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
inventory=$here/phone-native-wlan-audio.sh
stage_report=$(sh "$inventory" --stage "$2") || fail verified-staging-failed
printf '%s\n' "$stage_report"
work=$(printf '%s\n' "$stage_report" | sed -n 's/^marble_native_wlan_audio=staged|scope=private-tmpfs|directory=//p')
case "$work" in /run/marble-native-wlan-audio.??????) ;; *) fail unexpected-stage-path ;; esac
[ -d "$work" ] && [ ! -L "$work" ] || fail unexpected-stage-path
temporary=
cleanup()
{
    if [ -n "$temporary" ]; then rm -f -- "$temporary"; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

exec 9>/run/marble-native-wlan-audio.lock
flock -n 9 || fail activation-already-running
gadget=/config/usb_gadget/marble_witness
control_state=/sys/class/udc/a600000.usb/state
check_control()
{
    [ -r "$gadget/UDC" ] && [ -r "$control_state" ] && [ -r "$gadget/functions/ecm.usb0/ifname" ] &&
        [ "$(cat "$gadget/UDC")" = a600000.usb ] && [ "$(cat "$control_state")" = configured ] ||
        fail usb-control-gadget-unavailable
    interface=$(cat "$gadget/functions/ecm.usb0/ifname")
    case "$interface" in ''|*[!a-zA-Z0-9_.-]*) fail invalid-control-interface ;; esac
    ip -o -4 address show dev "$interface" | grep -Eq '[[:space:]]192\.168\.231\.1/30[[:space:]]' ||
        fail usb-control-address-unavailable
}
check_control

for module in $prerequisites $drivers; do
    vermagic=$(modinfo -F vermagic "$module") || fail "missing-mainline-module-$module"
    case "$vermagic" in '7.2.8 '*) ;; *) fail "unexpected-module-vermagic-$module" ;; esac
done

firmware=$(realpath -m -- /lib/firmware)
case "$firmware" in /lib/firmware|/usr/lib/firmware) ;; *) fail unexpected-firmware-path ;; esac
(
    cd "$work/lib/firmware"
    # Each root in the fixed profile list is a separate find argument.
    # shellcheck disable=SC2086
    find $files -type f -print
) > "$work/selected" || fail firmware-selection
[ -s "$work/selected" ] || fail empty-firmware-selection

# Check every target before publishing any files. Keep equal files in place.
while IFS= read -r file; do
    target=$firmware/$file
    [ "$(realpath -m -- "$target")" = "$target" ] && [ ! -L "$target" ] || fail unexpected-firmware-target
    parent=${target%/*}
    while [ ! -e "$parent" ]; do parent=${parent%/*}; done
    [ "$(findmnt -nr -o FSTYPE --target "$parent")" = tmpfs ] || fail firmware-target-not-tmpfs
    if [ -e "$target" ]; then
        [ -f "$target" ] || fail "firmware-conflict-$file"
        cmp -s "$work/lib/firmware/$file" "$target" || fail "firmware-conflict-$file"
    fi
done < "$work/selected"

while IFS= read -r file; do
    target=$firmware/$file
    [ ! -e "$target" ] || continue
    parent=${target%/*}
    mkdir -p -- "$parent"
    temporary=$(mktemp "$parent/.marble-firmware.XXXXXX")
    install -m 0644 -- "$work/lib/firmware/$file" "$temporary"
    ln -- "$temporary" "$target" || fail "cannot-publish-$file"
    rm -- "$temporary"
    temporary=
done < "$work/selected"
printf 'marble_native_activation=firmware-published|area=%s|scope=ram-root\n' "$area"

load_modules()
{
    for module in "$@"; do
        check_control
        timeout -k 2 8 modprobe --ignore-install "$module" || fail "module-load-$module"
    done
    check_control
}

wait_gate()
{
    pattern=$1
    attempt=0
    while [ "$attempt" -lt 12 ]; do
        check_control
        snapshot=$(sh "$inventory" --check) || fail inventory-failed
        if printf '%s\n' "$snapshot" | grep -Eq "$pattern"; then
            check_control
            printf '%s\n' "$snapshot"
            return 0
        fi
        attempt=$((attempt + 1))
        sleep 1
    done
    printf '%s\n' "$snapshot"
    return 1
}

# The fixed profile lists pass one module name per argument.
# shellcheck disable=SC2086
load_modules $prerequisites
wait_gate "$prerequisite_gate" || fail "$area-prerequisite-timeout"
# shellcheck disable=SC2086
load_modules $drivers
wait_gate "$ready_gate" || fail "$area-ready-timeout"
printf 'marble_native_activation=ready|area=%s|usb=ecm-configured\n' "$area"
