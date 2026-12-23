#!/bin/sh
# Read only. No display requests, wake locks, sensors started or client data.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
idset(){ echo "boot=$(cat /proc/sys/kernel/random/boot_id)|sensor=$(pidof sensorfwd)|mce=$(pidof mce)|lipstick=$(pidof lipstick)|pulse=$(pidof pulseaudio)"; }
start=$(idset)
echo "$start"
file=/sys/class/backlight/ae94000.dsi.0
bus(){ busctl --system --auto-start=no --timeout=1 call "$@"; }
elapsed(){ read -r t rest </proc/uptime;echo "${t%.*}"; }
stop=$(( $(elapsed) + 135 ))
previous=
while [ "$(elapsed)" -lt "$stop" ];do
 read -r up rest </proc/uptime
 read -r power < "$file/bl_power"
 read -r level < "$file/brightness"
 if [ "$power" = 4 ] && [ "$previous" = 4 ];then sleep 1;continue;fi
 previous=$power
 als=$(bus com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux)
 prox=$(bus com.nokia.SensorService /SensorManager/proximitysensor local.ProximitySensor proximity)
 state=$(bus com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_display_status)
 echo "t=$up|power=$power|status=$state|driver=$level|als=$als|prox=$prox"
 sleep .55
done
echo "end=$(idset)"
[ "$start" = "$(idset)" ]
