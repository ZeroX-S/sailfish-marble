#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
p=$(systemctl show -p MainPID --value marble-halium-sensor-hal)
ps -eo pid,ppid,comm | awk -v p="$p" '$1==p||$2==p||/sensor|ssc|sns/ {print}' |head -16
child=$(cat "/proc/$p/task/$p/children"|xargs)
if [ -n "$child" ] && [ -f "/proc/$child/maps" ];then
 readlink "/proc/$child/exe"
 awk '$6 ~ /sensor|libssc|libals|liblight|lib.*correct/ {print $6}' "/proc/$child/maps"|sort -u
fi
cat /vendor/etc/sensors/hals.conf
r=/run/marble-halium-sensor-registry/root/registry/sensors
for f in "$r"/persist/registry/tcs3701.als.config "$r"/config/lightSensorConfig.json "$r"/config/sm7475_tcs3701.json; do
 echo "file=${f##*/}"
 head -c 270 "$f";echo
done
ls -l /dev/*als* /sys/class/sensors/*light* /dev/sensors* 2>/dev/null||:
for f in /vendor/etc/sensors/*;do
 if [ -f "$f" ];then echo "sensor_hal_file=${f##*/}";fi
done
[ -n "$child" ] || exit 0
if [ -x /usr/bin/lxc-attach ] && [ -d /proc/"$child"/root/vendor ];then
 /usr/libexec/marble-official/busybox timeout -k 1 5 lxc-attach -n android --clear-env -- /system/bin/logcat -d -t 1600 -v brief '*:I' </dev/null 2>/dev/null | grep -E -i 'sensors[-_ ]hal|sensors[.: ]+|sensorservice|ambient.light|tcs3701|lux.*[a-z]|als[_: ]*(data|lux|event|sensor|enable)'|grep -iE 'light|[ _]als[_: ]|lux|tcs3701|error|fail' |tail -24|cut -c1-172 || :
fi
