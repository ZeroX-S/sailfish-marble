#!/bin/sh
# Read the actual sensorfwd view and the boot's wake paths without opening any input node.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
pid=$(pidof sensorfwd)
echo "pid=$pid"
tr '\000' '\n' </proc/"$pid"/cmdline
d=/usr/share/marble-halium/sensors/sensorfw-config.d
for f in /etc/sensorfw/primaryuse.conf "$d"/*.conf;do
 [ -e "$f" ] ||continue
 echo "$f"
 sha256sum "$f"
 rpm -qf "$f" ||:
 grep -Ei '^([[]|wakeup|sensor_type|powerstate_path|[[:alpha:]]+sensor[ =])' "$f" ||:
done
for f in /etc/mce/*marble*;do
 echo "$f"
 grep -Ei 'wake|gesture|doubletap|proximity|Goodix' "$f" ||:
done
for p in "$pid" 7872;do
 journalctl -b _PID="$p" -n 150 --no-pager -o cat |grep -Ei 'wake|hybris.*([[:digit:]]+|missing|not found)'|cut -b1-152 |head -13
done
busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager local.SensorManager availableSensorPlugins ||:
journalctl -b -u mce.service -o cat -n 120 --no-pager|grep -Ei 'wakeupsensor|sensorfw.*wake|suspend disabled' |cut -c1-180|tail -8
echo "end=$(cat /proc/sys/kernel/random/boot_id)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
