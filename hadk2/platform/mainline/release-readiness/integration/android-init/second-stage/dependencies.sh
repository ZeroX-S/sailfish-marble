#!/bin/sh
set -eu
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
for n in adaptation-marble-sensorfw-als adaptation-marble-sensor-inventory qt5-qtsensors-plugin-sensorfw;do
 echo "package=$n"
 rpm -q --whatrequires "$n" ||:
 rpm -q --requires "$n" |grep -E '^(qt|adaptation-marble|sensorfw|ssu-)'||:
done
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
