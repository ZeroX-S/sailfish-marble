#!/bin/sh
set -eu

bounded()
{
    if command -v timeout >/dev/null 2>&1; then
        timeout "$@"
    else
        /marble-net/.watchdog/busybox timeout "$@"
    fi
}

[ "$(uname -r)" = 5.10.245-gki-g992742f9cdcc ]
[ -f /run/marble-halium-dedicated-kernel ]
tr '\000' '\n' < /sys/firmware/devicetree/base/compatible |
    grep -Exq 'xiaomi,marble|qcom,ukee(-mtp)?'

case "${1:-}" in
    wifi)
        /sbin/modprobe cnss2
        /sbin/modprobe qca_cld3_qca6490
        for _ in 1 2 3 4 5; do
            [ ! -w /sys/kernel/cnss/fs_ready ] || break
            sleep 1
        done
        pci=/sys/bus/pci/devices/0000:01:00.0
        [ "$(cat "$pci/vendor")" = 0x17cb ]
        [ "$(cat "$pci/device")" = 0x1103 ]
        [ "$(basename "$(readlink "$pci/driver")")" = cnss_pci ]
        printf '1\n' > /sys/kernel/cnss/fs_ready
        printf '%s\n' 'marble_halium_wlan=cnss-ready|pci=0000:01:00.0|driver=cnss_pci'
        ;;
    audio)
        firmware=/sys/firmware/devicetree/base/soc/qcom,msm-adsp-loader/adsp-fw-name
        [ "$(tr -d '\000' < "$firmware")" = adsp2.mdt ]
        /sbin/modprobe qcom_q6v5_pas
        /sbin/modprobe qti_battery_charger_main
        for _ in 1 2 3 4 5; do
            for path in /sys/class/remoteproc/remoteproc*/name; do
                [ -r "$path" ] || continue
                [ "$(cat "$path")" = 3000000.remoteproc-adsp ] || continue
                node=${path%/name}
                if [ "$(cat "$node/state")" = offline ]; then
                    printf 'adsp2.mdt\n' > "$node/firmware"
                    # The inner shell expands the remoteproc path passed as its first argument.
                    # shellcheck disable=SC2016
                    bounded 18 /bin/sh -ec 'printf "start\n" > "$1/state"' sh "$node"
                fi
                [ "$(cat "$node/state")" = running ]
                [ "$(cat "$node/firmware")" = adsp2.mdt ]
                /sbin/modprobe qcom-hv-haptics
                printf '%s\n' 'marble_halium_audio=adsp-ready|firmware=adsp2.mdt'
                exit 0
            done
            sleep 1
        done
        exit 1
        ;;
    *) exit 2 ;;
esac
