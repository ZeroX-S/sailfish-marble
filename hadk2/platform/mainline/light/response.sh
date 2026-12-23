#!/bin/sh
# Light-only fixture in a PID, mount, network and IPC namespace. It never
# has access to a live D-Bus socket, Binder, storage or panel.
set -eu
[ ! -e /sys/power ] && [ ! -e /dev/binder ] && [ ! -e /dev/input/event2 ] ||exit 60
[ "$(stat -f -c %T /sys/class/backlight)" = tmpfs ]
[ -f /run/mbl-mce-emulation ]
[ "$$" != 1 ]
# Delay comparable to the observed initial event. Trigger the high level
# only on the second subscription. Log inputs outside of the sensor socket.
if mkdir /run/light-once 2>/dev/null;then lux=0;else lux=2500;fi
sleep .155
t=$(awk '{printf "%.0f\n",$1*1000000}' /proc/uptime)
echo "target=$lux|t=$t" >&2
printf '%s %s\n' "$t" "$lux"
read -r none && exit 17
echo "released=$lux" >&2
