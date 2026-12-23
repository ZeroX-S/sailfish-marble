#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
n=adaptation-marble-dsme-temperature
rpm -q --qf 'observer=%{NEVRA}|%{SHA1HEADER}\n' "$n"
rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort |sha256sum |awk '{print "all="$1}'
rpm -qa --qf '%{NAME}\t%{NEVRA}|%{SHA1HEADER}\n' |awk -F'\t' -v name="$n" '$1!=name{print $2}'|sort|sha256sum|awk '{print "other="$1}'
rpm -qa --qf '%{NAME} %{SHA1HEADER}\n'|grep '^adaptation-marble-'|sort|sha256sum|awk '{print "board="$1}'
rpm -V --noscripts glibc-common "$n" dsme adaptation-marble-native-aw88263s
for f in /run/marble-obs-disk.*;do [ ! -e "$f" ] ||exit 40;done
echo "headers=$(rpm -qa|wc -l)|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
