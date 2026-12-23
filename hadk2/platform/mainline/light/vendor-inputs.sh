#!/bin/sh
# Only board configuration, module labels and sensor-service descriptors.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
p=$(systemctl show -p MainPID --value marble-halium-sensor-hal)
child=$(cat "/proc/$p/task/$p/children"|xargs)
[ "$(readlink /proc/"$child"/exe)" = /vendor/bin/hw/android.hardware.sensors@2.1-service.multihal ]
v=/proc/$child/root/vendor
r=/run/marble-halium-sensor-registry/root/registry/sensors
for f in "$r"/config/*3701*.json "$r"/config/lightSensorConfig.json;do
 [ -f "$f" ] ||continue
 name=${f##*/}
 sha256sum "$f"
 for dir in "$v/etc/sensors/config" "$v/etc/sensors" "$v/etc";do
  [ ! -f "$dir/$name" ] ||sha256sum "$dir/$name"
 done
 if [ "$name" != lightSensorConfig.json ];then
  grep -Ei 'config|data_type|hw_id|irq|bus_|is_dri|als|prox|coeff|lux|suid|version|calib|op_mode|poll|res_idx' "$f" |head -42|cut -c1-170
 fi
done
for dir in "$v/etc/sensors" "$r"/persist/registry "$r/config" "$v/lib64" "$v/bin/hw";do
 echo "dir=${dir##*/}"
 ls -1 "$dir" |grep -iE '(als|ambient|light[sS]?[^_a-z]|rgb|tcs|prox|under|eyes|cct|pocket|touch[.]|display[.]config|sscrpc|sns_reg)'|head -48
done
for f in /proc/"$child"/fd/*;do
 link=$(readlink "$f"||:)
 case "$link" in /sys/*|/dev/*)
 if echo "$link" |grep -qiE 'light|disp|dsi|als|touch|prox|input|dri|sensors|fb[0-9]';then echo "open=$link";fi;;esac
done
for x in "$v"/lib64/sensors.ssc.so "$v"/lib64/sensors.touch.detect.so "$v"/lib64/libsensors*.so;do
 [ -f "$x" ] ||continue
 echo "driver=${x##*/}"
 /usr/libexec/marble-official/busybox strings "$x" |grep -iE '/(sys/|dev/|persist/|vendor/etc/)|^persist\.(vendor\.)?(sensor|sns)|tcs3701|lightSensorConfig|PANEL_INFO' |grep -Ei 'als|sns|ambient|panel|touch|display|light|lux|prox|bright|sys/class|sensor'|cut -c1-132|sort -u |head -35
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|pid=$(pidof sensorfwd)"
