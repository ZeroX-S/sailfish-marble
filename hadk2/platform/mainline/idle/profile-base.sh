#!/bin/sh
set -eu
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
d=/usr/share/marble-halium/sensors/sensorfw-config.d
ls -lad "$d"
ls -la "$d"
rpm -qf "$d"
rpm -q --qf '%{NEVRA}|%{SHA1HEADER}\n' adaptation-marble-halium-sensors sensorfw-qt5 hybris-libsensorfw-qt5-binder
(rpm -V --noscripts adaptation-marble-halium-sensors || :) |awk '/\/\._/{n++; next} {print} END{print "sidecars="n}'
for f in /usr/share/marble-halium/sensors/*sha* /usr/share/marble-halium/sensors/*SHA*;do [ ! -f "$f" ] ||grep -i 'config.d' "$f" ||:;done
cat /etc/sensorfw/primaryuse.conf |grep -Ei '^([a-z]+adaptor|\[plugins)'
ls /usr/lib64/sensord-qt5 |grep -E 'libhybris|[a-z]sensor-'
grep -i 'wake' /etc/xdg/QtProject/Sensors.conf ||:
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
