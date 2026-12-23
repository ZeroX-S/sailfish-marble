#!/bin/sh
# Read-only sensor endpoints and diagnostics available in this specific boot.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for tool in python3 qml qmlscene qmltestrunner dbus-send dbus-monitor gdbus busctl sensord sensorclient sensorfw-qt5 test-sensorfw;do command -v "$tool" ||:;done
if command -v python3 >/dev/null;then
 python3 -IB - <<'PY'
from importlib.util import find_spec
for name in ['dbus','gi','PySide2','PyQt5','ctypes']:
 print(name,find_spec(name) is not None)
PY
fi
p=$(pidof sensorfwd); echo "sensorfwd=$p"
p2=$(systemctl show marble-halium-sensor-hal -p MainPID --value)
echo "hal=$p2"
for f in /usr/lib64/sensord-qt5/libalssensor-qt5.so /usr/lib64/sensord-qt5/libhybrisalsadaptor-qt5.so /usr/lib64/libhybrissensorfw-qt5.so.1.0.0;do
 sha256sum "$f" "/proc/$p/root$f"
 awk -v f="$f" '$6==f && $2~/x/ { print "mapped="$5"|"$6 }' "/proc/$p/maps"
done
rpm -q sensorfw-qt5 hybris-libsensorfw-qt5-binder adaptation-marble-sensorfw-als
ls -l /sys/kernel/tracing/uprobe_events /sys/kernel/tracing/instances/ 2>/dev/null|head -8 ||:
for f in /sys/kernel/tracing/current_tracer /sys/kernel/tracing/tracing_on /sys/class/backlight/ae94000.dsi.0/bl_power /sys/class/power_supply/qcom-battmgr-bat/temp;do [ ! -f "$f" ] ||echo "$f=$(cat "$f")";done
busctl --system --timeout=3 --auto-start=no introspect com.nokia.SensorService /SensorManager/alssensor local.ALSSensor |grep -Ei 'standby|lux|\.start|\.stop|active|isrunning|valid' ||:
busctl --system --timeout=3 --auto-start=no introspect com.nokia.SensorService /SensorManager local.SensorManager |grep -E '(request|release)Sensor' ||:
echo "screen=$(busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_display_status)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
