#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
systemd-socket-activate --help|head -30
echo 'qt'
for f in /usr/lib64/libQt5Sensors.so.5 /usr/lib64/libQt5Network.so.5 /usr/lib64/libsensorfw-qt5.so.0 /usr/lib64/libsensordatatypes-qt5.so.1 /usr/bin/systemd-socket-activate /etc/xdg/QtProject/Sensors.conf;do [ ! -e "$f" ] ||sha256sum "$f";done
command -v capsh
id -u defaultuser
systemctl show sensorfwd.service -p MainPID -p ActiveState -p NRestarts
for f in /usr/lib64/marble-ssc /usr/libexec/marble-als /usr/lib64/sensord-qt5/libmarblealsadaptor-qt5.so /etc/systemd/system/marble-als.socket;do [ ! -e "$f" ] || echo "existing=$f";done
for f in /usr/lib64/qt5/plugins/sensors/*.so;do echo "client=$(basename "$f")";done
cat /sys/class/backlight/ae94000.dsi.0/bl_power
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
