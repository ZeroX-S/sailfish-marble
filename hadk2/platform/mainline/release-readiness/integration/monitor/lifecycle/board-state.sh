#!/bin/sh
# Device observation only. Refuse to sample without a new boot, correct tree
# and the verified driver. No binding, module insertion or policy writes.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
echo "kernel=$(uname -r)"
fail(){ echo "board_observation=blocked|reason=$1";exit 2; }
[ "$boot" != 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ] || fail unchanged-boot
[ "$(uname -r)" = 7.2.8-marble-hadk2 ] ||fail unrelated-kernel
[ -n "${PREVIOUS_BOOT:-}" ] && [ "$PREVIOUS_BOOT" != "$boot" ] ||fail previous-boot-required
p=/proc/device-tree/soc@0/spmi@c400000/pmic@0
node=$p/adc@3100
[ "$(tr -d '\000' <"$node/compatible")" = qcom,spmi-adc7 ] ||fail controller
[ "$(tr -d '\000' <"$p/adc-tm@3400/status")" = disabled ] ||fail thermal-policy-changed
[ "$(find "$node" -mindepth 1 -maxdepth 1 -type d|wc -l)" -eq 12 ] ||fail channel-count
case "${READ_SAMPLES:-0}" in 0|1) ;;*)fail sample-mode;;esac
dev=/sys/bus/platform/devices/c400000.spmi:pmic@0:adc@3100
[ -L "$dev/driver" ] && [ "$(basename "$(readlink "$dev/driver")")" = qcom-spmi-adc5 ] ||fail unbound
set -- "$dev"/iio:device*
[ "$#" = 1 ] && [ -d "$1" ] ||fail iio-device
iio=$1
bytes(){ od -An -tx1 -v "$1" |tr -d ' \n'; }
count=0
while read -r id label;do
 dir=$node/channel@$id
 [ "$(bytes "$dir/reg")" = "$(printf '%08x' "0x$id")" ] ||fail reg
 [ "$(tr -d '\000' <"$dir/label")" = "$label" ] ||fail label
 [ "$(bytes "$dir/qcom,pre-scaling")" = 0000000100000001 ] ||fail pre-scaling
 case "$id" in
  3|103|303|403) ;;
  *)
   [ -e "$dir/qcom,ratiometric" ] ||fail ratio
   [ "$(bytes "$dir/qcom,hw-settle-time")" = 000000c8 ] ||fail settling;;
 esac
 set -- "$iio"/in_temp*_"$label"_input
 [ "$#" -eq 1 ] && [ -r "$1" ] ||fail "missing-input-$id"
 echo "path=$id|label=$label|file=$(basename "$1")"
 if [ "${READ_SAMPLES:-0}" = 1 ];then
  for seqno in 1 2;do
   val=$(/usr/libexec/marble-official/busybox timeout -k 1 2 cat "$1") ||fail "read-$id"
   printf '%s\n' "$val"|grep -Eq '^-?[0-9]+$' ||fail "format-$id"
   echo "sample=$id|seq=$seqno|mC=$val"
  done
 fi
 count=$((count+1))
done <<'SENSORS'
3 pmk8350_die_temp
103 pm8350_die_temp
303 pm8350b_die_temp
403 pmr735a_die_temp
144 pm8350_msm_therm
145 pm8350_cam_flash_therm
146 pm8350_hot_pocket_therm
347 pm8350b_rear_tof_therm
34d pm8350_wide_rfc_therm
44a pm8350b_usb_conn_therm
44b pm8350b_wl_chg_therm
44c pmk8350_xo_therm
SENSORS
[ "$count" -eq 12 ] && [ "$boot" = "$(cat /proc/sys/kernel/random/boot_id)" ] ||fail identity
echo "board_observation=complete|channels=12|sampled=${READ_SAMPLES:-0}|calibrated=0|surface_certified=0"
