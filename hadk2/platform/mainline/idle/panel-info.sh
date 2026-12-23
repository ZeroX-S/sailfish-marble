#!/bin/sh
set -eu
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for f in bl_power brightness max_brightness; do
 v=/sys/class/backlight/ae94000.dsi.0/$f
 [ ! -r "$v" ] ||echo "$f=$(cat "$v")"
done
busctl --system --auto-start=no --timeout=2 introspect com.nokia.mce /com/nokia/mce/request |grep -Ei 'proximity|light|display_status|als_|backlight' |head -12
for k in als_enabled als_autobrightness display_brightness;do busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_config o "/system/osso/dsm/display/$k" |sed "s/^/$k=/";done
for d in /sys/class/remoteproc/remoteproc*;do echo "processor=$(cat "$d/name")|state=$(cat "$d/state")";done
systemctl show sensorfwd -p MainPID -p NRestarts -p ActiveState
busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/proximitysensor local.ProximitySensor proximity
busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux
journalctl -b _PID="$(pidof sensorfwd)" --no-pager -o cat -n 80|grep -Ei 'proxim|light|als[^a-z]|fail|error'|cut -b 1-148 |tail -8
