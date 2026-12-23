#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot="$(cat /proc/sys/kernel/random/boot_id)"
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
echo "lipstick=$(pidof lipstick)"
echo "mce=$(pidof mce)"
echo "sensorfwd=$(pidof sensorfwd)"
echo "lux=$(busctl --system --timeout=2 --auto-start=no call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux || echo not-queried)"
echo "uptime=$(cut -d' ' -f1 /proc/uptime)"
