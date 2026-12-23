#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
systemctl show mce.service -p ActiveState -p MainPID -p NRestarts -p FailureAction -p StartLimitAction -p OnFailure -p ExecStart -p NeedDaemonReload -p WantedBy -p BoundBy -p ConsistsOf -p Restart -p RequiredBy
for file in /etc/mce/*.ini;do
 [ -f "$file" ] ||continue
 echo "ini=$file"
 grep -Ei '^(\[.*(ALS|Light|Brightness|Display|LED|Hybris|Module).*\]|Modules=|/sys/|[A-Za-z]*(Backlight|Bright|Display|sensor|path|ALS|LUX)[A-Za-z]*=)' "$file" |grep -iv 'ledpattern' |head -22
done
m=$(pidof mce)
awk '$2~/x/&&$6~/\/mce\/modules\//{print $6}' /proc/$m/maps|sort -u
for f in /etc/mce/*marble* /usr/libexec/marble-als/mce /proc/"$m"/exe /usr/lib64/mce/modules/marble-mempsi.so /usr/lib64/marble-als/libalssensor-qt5.so /usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so;do [ ! -f "$f" ] ||sha256sum "$f";done
bus(){ busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$@"; }
for key in get_memory_level get_display_status get_tklock_mode get_call_state;do echo "$key=$(bus "$key")";done
for key in als_enabled als_autobrightness display_brightness;do echo "$key=$(bus get_config o "/system/osso/dsm/display/$key")";done
for key in max_brightness brightness bl_power;do echo "$key=$(cat /sys/class/backlight/ae94000.dsi.0/$key)";done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
