#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
rpm -q --qf 'package=%{NEVRA}|%{SHA1HEADER}\n' adaptation-marble-sensorfw-als adaptation-marble-native-aw88263s adaptation-marble-mce-memory adaptation-marble-dsme-temperature adaptation-marble-ims-events sensorfw-qt5 mce
rpm -V --noscripts adaptation-marble-sensorfw-als
for n in mce sensorfwd;do
 p=$(pidof "$n")
 echo "proc=$n|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)|exe=$(readlink /proc/"$p"/exe)"
 sha256sum "/proc/$p/exe"
 systemctl show "$n" -p ActiveState -p NRestarts -p DropInPaths -p NeedDaemonReload -p RequiredBy -p BoundBy
 awk '/marble-als|alssensor-qt5|memory-level|memnotify|marble-memory/{print $6}' "/proc/$p/maps"|sort -u
done
sha256sum /usr/lib64/marble-als/libalssensor-qt5.so /usr/lib64/sensord-qt5/libalssensor-qt5.so /proc/"$(pidof sensorfwd)"/root/usr/lib64/sensord-qt5/libalssensor-qt5.so
for f in /usr/lib/systemd/system/mce.service.d/99-marble-light.conf /usr/libexec/marble-als/mce /usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf;do
 if [ -f "$f" ];then sha256sum "$f";else echo "absent=$f";fi
done
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|brightness=$(cat /sys/class/backlight/ae94000.dsi.0/brightness)"
busctl --system --timeout=2 --auto-start=no call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux ||:
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
