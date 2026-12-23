#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
n=qt5-qtsensors-plugin-sensorfw
rpm -V --noscripts "$n" qt5-qtsensors
rpm -q --qf '%{NEVRA}|%{SHA1HEADER}\n' "$n" qt5-qtsensors
rpm -q --requires "$n"
rpm -q --provides "$n"
rpm -q --whatrequires "$n"
rpm -ql "$n"
rpm -q --scripts "$n"
rpm -qf /etc/xdg/QtProject/Sensors.conf
cat /etc/xdg/QtProject/Sensors.conf
ls -l /usr/lib64/qt5/plugins/sensors
rpm -q --requires adaptation-marble-sensorfw-als
for n in mce sensorfwd lipstick jolla-camera maliit-server;do
 p=$(pidof "$n" || :);[ -n "$p" ] && [ -e "/proc/$p/maps" ] ||continue
 awk -v n="$n" '$2~/x/&& $6~/qt5\/plugins\/sensors\//{print "consumer="n"|provider="$6}' /proc/"$p"/maps
done
for lib in /usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so /usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so;do
 sha256sum "$lib"
 ldd -r "$lib" 2>&1 |grep -E 'undefined|not found|libQt5Sensors|libsensorfw'|head -10
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
