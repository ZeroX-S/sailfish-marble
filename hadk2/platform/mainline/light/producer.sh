#!/bin/sh
# Board resources only. No personal calibration values or diagnostic graphics buffers.
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
p=$(systemctl show -p MainPID --value marble-halium-sensor-hal)
child=$(cat "/proc/$p/task/$p/children"|xargs)
[ "$(readlink /proc/"$child"/exe)" = /vendor/bin/hw/android.hardware.sensors@2.1-service.multihal ]
v=/proc/$child/root/vendor
bb=/usr/libexec/marble-official/busybox
for dir in bin bin/hw etc/init lib64 lib64/hw;do
 ls "$v/$dir"|grep -Ei 'displayfeature|sensormanager|xiaomi\.hardware\.display|mial_|mi_?(sensor|disp)|ambient|aals|sensor(s|hub)?\.|(back|front)light|touchfeature'|sed "s@^@$dir/@"|head -25
done
for f in "$v"/bin/*displayfeature* "$v"/bin/hw/*displayfeature* "$v"/lib64/*displayfeature* "$v"/lib64/hw/*displayfeature* "$v"/lib64/hw/*[Dd]isplay[Ff]eature* "$v"/lib64/*[Ss]ensor*.so;do
 [ -f "$f" ] ||continue
 printf 'driver=%s\n' "${f##*/}"
 "$bb" strings "$f"|grep -Ei 'lightSensorConfig|als(\.|_)(cal|reg|cwb|config)|cwbInfo|tcs370|als.*bright|bright.*als|[.]als[.]|\bals_[a-z]|panel_Info_cali|ambient_light|light_sensor|light_sensor_rgb'|grep -E '^[/a-zA-Z_. -]+'|sort -u|head -18|cut -c1-134
done
for f in "$v"/etc/init/*displayfeature* "$v"/etc/init/*sensor*;do
 [ -f "$f" ] ||continue
 echo "rc=${f##*/}";grep -E '^service |lightSensorConfig|/sys/class/(touch|backlight)|^on property:.*sensor' "$f" |head -12
done
r=/run/marble-halium-sensor-registry/root/registry/sensors
for f in "$r"/persist/registry/tcs3701*.*; do
 if [ -f "$f" ];then echo "source=${f##*/}|bytes=$(wc -c <"$f")";fi
done
grep -E '"[a-zA-Z_]+"[ :]+\{' "$r/config/lightSensorConfig.json"|head -20|cut -c1-86
cat "$r/config/tcs3701.json" |head -58
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
