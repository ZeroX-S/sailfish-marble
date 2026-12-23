#!/bin/sh
# Only retrieve existing state. No new subscription or activation request.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
p=$(pidof sensorfwd)
echo "daemon=$p"
for t in 1 2 3;do
 echo "poll=$t|uptime=$(cut -d' ' -f1 /proc/uptime)"
 echo "current=$(busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_display_status)"
 echo "brightness=$(cat /sys/class/backlight/ae94000.dsi.0/brightness)"
 echo "cached=$(busctl --system --timeout=2 --auto-start=no call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux)"
 [ "$t" = 3 ] ||sleep 1
done
for key in als_enabled als_autobrightness als_poll_enabled;do
 busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_config o "/system/osso/dsm/display/$key" 2>/dev/null |sed "s/^/$key=/" ||:
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)|pid=$(pidof sensorfwd)"
