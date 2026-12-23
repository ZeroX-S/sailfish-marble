#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
t=/sys/kernel/debug/tracing
[ "$(wc -l < "$t/uprobe_events")" = 0 ]
[ "$(cat "$t/tracing_on"):$(cat "$t/current_tracer")" = 0:nop ]
for f in "$t"/instances/marbleALS_* "$t"/instances/marble_als_* /run/marble-als-session.* /run/marble-als-uprobe.* /run/marble-alscc.* /run/marble-als-live.*;do
 if [ -e "$f" ] || [ -L "$f" ];then echo "leftover=$f";exit 45;fi
done
echo "trace=root-off|remaining=0|scratch=0"
for p in sensorfwd mce dsme-server lipstick pulseaudio usb_moded;do
 id=$(pidof "$p")
 echo "$p=$id|start=$(awk '{print $22}' "/proc/$id/stat")"
done
pid=$(pidof sensorfwd)
echo "override=$(busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor standbyOverride)"
echo "display=$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_display_status)"
echo "temper=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "failures=$(systemctl --failed --no-legend|wc -l)"
systemctl show sensorfwd -p MainPID -p NRestarts -p NeedDaemonReload -p DropInPaths
rpm -q adaptation-marble-sensorfw-als qt5-qtsensors-plugin-sensorfw hybris-libsensorfw-qt5-binder
rpm -V --noscripts adaptation-marble-sensorfw-als qt5-qtsensors-plugin-sensorfw hybris-libsensorfw-qt5-binder
sha256sum /proc/"$pid"/root/usr/lib64/sensord-qt5/libalssensor-qt5.so /usr/lib64/marble-als/libalssensor-qt5.so /usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so /etc/xdg/QtProject/Sensors.conf
cat /usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf
[ ! -e /usr/libexec/marble-als/mce ] && [ ! -e /usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so ] ||exit 46
echo 'private_qt_and_mce=absent'
for f in /etc/xdg/QtProject/Sensors.conf;do grep '^\(QLightSensor\|QAmbientLightSensor\|QAccelerometer\)' "$f" ||:;done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
