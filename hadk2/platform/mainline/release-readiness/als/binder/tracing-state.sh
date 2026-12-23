#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for t in /sys/kernel/tracing /sys/kernel/debug/tracing;do [ ! -r "$t/available_events" ] ||break;done
echo "trace_root=$t"
if [ -r "$t/available_events" ];then
 findmnt -rn -o FSTYPE --target "$t"
 echo "root_tracing=$(cat "$t/tracing_on")|tracer=$(cat "$t/current_tracer")"
 for p in instances uprobe_events dynamic_events;do [ ! -e "$t/$p" ] ||echo "available=$p";done
 if [ -r "$t/uprobe_events" ];then echo "registrations=$(wc -l < "$t/uprobe_events")";fi
 grep -iE '(^sensors?:|als:|light:|sensorfw)' "$t/available_events" |head -10 ||:
fi
p=$(pidof sensorfwd)
echo "pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
echo "sensor_threads=$(ls -1 "/proc/$p/task" |wc -l)"
echo "request_override=$(busctl --system --timeout=2 --auto-start=no call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor standbyOverride)"
echo "sensor_endpoint=$(stat -c %a:%u:%g:%i /run/sensord.sock)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
