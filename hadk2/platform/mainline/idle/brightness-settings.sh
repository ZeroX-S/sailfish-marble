#!/bin/sh
# Report only feature conditions in installed system settings QML.
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
ssu-sysinfo -f |grep -iE 'light|sensor|compass'
for dir in /usr/share/jolla-settings /usr/share/jolla-settings-system /usr/share/sailfish-settings /usr/share/lipstick-jolla-home-qt5 /usr/share/settings /usr/share/jolla-settings-accounts;do
 [ -d "$dir" ] || continue
 grep -riEn 'Feature_LightSensor|hasLightSensor|ambientLightSensor|als_autobrightness|autoBrightness|adaptiveBrightness|LightSensor\b' "$dir" --include='*.qml' --include='*.json' 2>/dev/null|cut -c1-192|head -20
done
rpm -qa|grep -E 'jolla-settings.*system|sailfish-settings.*(system|display)|ssu-sysinfo'|sort
ls -l /usr/share/csd/settings.d/*marble*
echo "remote=$(cat /sys/class/remoteproc/remoteproc0/name)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
