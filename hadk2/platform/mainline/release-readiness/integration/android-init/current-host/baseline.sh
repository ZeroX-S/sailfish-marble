#!/bin/sh
# Read only active runtime and the board package additions.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)|pid=$(lxc-info -n android -pH)"
qf='%{NEVRA}|%{SHA1HEADER}\n'
all=$(rpm -qa --qf "$qf"|sort)
echo "headers=$(printf '%s\n' "$all"|wc -l)|names=$(rpm -qa --qf '%{NAME}\n'|sort -u|wc -l)|digest=$(printf '%s\n' "$all"|sha256sum|cut -c1-64)"
echo "without_cm20=$(printf '%s\n' "$all"|grep -v '^adaptation-marble-connmand-cm20-'|sha256sum|cut -c1-64)"
printf '%s\n' "$all"|grep -E '^adaptation-marble-(init-policy|connmand-cm20|native-aw88263s|pinyin-compat|gallery-preview|usb-modes)-'
for proc in mce connmand pulseaudio lipstick sensorfwd;do
 p=$(pidof "$proc")
 echo "proc=$p|name=$proc|start=$(awk '{print $22}' /proc/"$p"/stat)|exe=$(readlink /proc/"$p"/exe)"
done
echo "kgsl=$(cat /sys/class/kgsl/kgsl-3d0/dev)|wifi=$(cat /sys/class/net/wlan0/carrier)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(systemctl --failed --no-legend|wc -l)"
for name in /run/mbl-estage.* /run/marble-alscc.* /run/mbl-keys.*;do [ ! -e "$name" ] && [ ! -L "$name" ] ||exit 7;done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
