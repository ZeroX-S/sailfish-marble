#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for n in qt5-qtsensors-plugin-sensorfw adaptation-marble-halium-sensors adaptation-marble-sensorfw-als patterns-sailfish-mw adaptation-marble-sensor-inventory;do
 rpm -q --qf 'pkg=%{NEVRA}|%{SHA1HEADER}\n' "$n"
 rpm -q --requires "$n" |grep -E 'qt5-qtsensors|libqtsensors_sensorfw|marble-sensorfw' ||:
done
rpm -q --whatrequires libqtsensors_sensorfw.so\(\)\(64bit\) ||:
rpm -q --whatrequires adaptation-marble-sensorfw-als
rpm -ql adaptation-marble-sensorfw-als
ls -ld /usr/lib64/marble-als /usr/lib/systemd/system/mce.service.d
find /etc/xdg/QtProject -maxdepth 2 -iname '*sensors*'
echo "power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
