#!/bin/sh
# Identify the installed library and consumer without starting them.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
t=/usr/lib64/libnemothumbnailer-qt5.so.1.0.12
owner=$(rpm -qf --qf '%{NAME}' "$t")
rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' "$owner" mlite-qt5 qt5-qtgui qt5-qtcore qt5-qtdbus
rpm -V --noscripts "$owner" mlite-qt5 qt5-qtgui qt5-qtcore qt5-qtdbus
ls -l /usr/lib64/libnemothumb* /usr/lib64/libmlite*
sha256sum "$t" /usr/lib64/libQt5Gui.so.5 /usr/lib64/libQt5Core.so.5 /usr/lib64/libQt5DBus.so.5 /usr/lib64/libmlite5.so.0
echo "started=$(awk '{print $22}' /proc/16571/stat)|desktop=$(awk '{print $22}' /proc/14607/stat)"
for f in /run/marble-photo.* /run/marble-alscc.*;do [ ! -e "$f" ];done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
