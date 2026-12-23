#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
systemctl show wayland.service -p MainPID -p ExecMainStartTimestampMonotonic -p Type -p Job -p ActiveState -p SubState -p NRestarts -p TimeoutStartUSec -p NeedDaemonReload -p JobTimeoutAction -p FailureAction -p FragmentPath
systemctl list-jobs --no-legend
ls -ld /etc/systemd/system/sensorfwd.service.d /run/systemd/system/sensorfwd.service.d /usr/lib/systemd/system/sensorfwd.service.d/* 2>/dev/null ||:
for a in /usr/lib/systemd/system/sensorfwd.service*/*.conf /etc/mce/9*;do echo "$a";done
p=$(pidof sensorfwd)
awk '/qt5\/libhybris|qt5\/lib[[:alpha:]]+sensor-qt5/{print $6}' /proc/$p/maps | sort -u
busctl --system --timeout=2 --auto-start=no call com.nokia.SensorService /SensorManager local.SensorManager availableSensorPlugins ||:
for f in /SensorManager/alssensor /SensorManager/proximitysensor;do busctl --system --auto-start=no --timeout=2 introspect com.nokia.SensorService "$f" | grep -E 'interface|Valid|standbyOverride|proximity|lux|[Ss]ession'|head -18;done
systemctl --failed --no-legend
echo "power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
