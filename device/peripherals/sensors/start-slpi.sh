#!/bin/sh
# One bounded hardware operation. Run after the base CNSS/ADSP barrier succeeds.
set -eu
systemctl is-active --quiet marble-hw-prep.service
adsp=
slpi=
for dev in /sys/class/remoteproc/remoteproc*; do
    case "$(cat "$dev/name")" in
        3000000.remoteproc-adsp) adsp=$dev ;;
        2400000.remoteproc-slpi) slpi=$dev ;;
    esac
done
test -n "$adsp" && test -n "$slpi"
test "$(cat "$adsp/state")" = running
test "$(cat "$adsp/firmware")" = adsp2.mdt
test "$(tr -d '\000' < /sys/firmware/devicetree/base/soc/qcom,msm-ssc-sensors/qcom,firmware-name)" = slpi2.mdt
/sbin/modprobe marble-pd-mapper
/sbin/modprobe sensors_ssc
case "$(cat "$slpi/state")" in
    offline) printf '1\n' > /sys/kernel/boot_slpi/boot ;;
    running) ;;
    *) exit 1 ;;
esac
for tick in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if [ "$(cat "$slpi/state")" = running ]; then
        test "$(cat "$slpi/firmware")" = slpi2.mdt
        exit
    fi
    sleep 1
done
exit 1
