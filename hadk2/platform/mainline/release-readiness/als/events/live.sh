#!/bin/sh
# Check live plugin ownership, light metadata and user/session state only.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
echo "kernel=$(uname -r)"
for u in sensorfwd.service marble-halium-sensor-hal.service marble-halium-sensor-registry.service mce.service;do
 printf 'unit=%s|' "$u"
 systemctl show "$u" -p MainPID -p NRestarts -p ActiveState -p Result |tr '\n' '|'
 echo
done
rpm -q adaptation-marble-sensorfw-als sensorfw-qt5 hybris-libsensorfw-qt5-binder qt5-qtsensors-plugin-sensorfw adaptation-marble-halium-sensors
rpm -V --noscripts adaptation-marble-sensorfw-als sensorfw-qt5 hybris-libsensorfw-qt5-binder qt5-qtsensors-plugin-sensorfw
p=$(pidof sensorfwd)
for lib in /usr/lib64/sensord-qt5/libalssensor-qt5.so /usr/lib64/sensord-qt5/libhybrisalsadaptor-qt5.so /usr/lib64/libhybrissensorfw-qt5.so.1 /usr/sbin/sensorfwd;do
 sha256sum "$lib" "/proc/$p/root$lib"
done
sha256sum /usr/lib64/marble-als/libalssensor-qt5.so
awk '$6 ~ /\/(libalssensor|libhybrisalsadaptor|libhybrissensorfw)[^/]+so/ && $2~/x/ { print "mapped="$5"|"$6 }' "/proc/$p/maps"
systemctl show sensorfwd.service -p DropInPaths -p NeedDaemonReload
for f in /sys/class/backlight/ae94000.dsi.0/bl_power /sys/class/backlight/ae94000.dsi.0/brightness /sys/class/remoteproc/remoteproc0/name /sys/class/remoteproc/remoteproc0/state /sys/class/power_supply/qcom-battmgr-bat/temp;do echo "$f=$(cat "$f")";done
for m in lux getAvailableIntervals interval;do
 echo "probe=$m|$(busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor "$m")"
done
echo "display=$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_display_status)"
for c in /usr/share/marble-halium/sensors/sensorfw-config.d/*.conf;do
 [ -r "$c" ] || continue
 echo "config=$(basename "$c")"
 grep -Ei '^(alssensor|alsadaptor|proximitysensor|proximityadaptor|[[]als[]])' "$c" || :
done
for f in /sys/class/input/event*/device/name;do if grep -iwq als "$f";then echo 'evdev_light=detected';fi;done
echo "failed=$(systemctl --no-pager --failed --no-legend|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]

