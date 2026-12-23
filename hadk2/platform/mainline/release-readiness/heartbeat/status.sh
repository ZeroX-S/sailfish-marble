#!/bin/sh
# Metadata for the timer service only. No alarm names, events or calendar data.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo boot="$(cat /proc/sys/kernel/random/boot_id)"
rpm -q libiphb dsme timed-qt5 timed-qt5-tools
rpm -V --noscripts libiphb dsme
grep -i 'iphb' /proc/net/unix|awk '{print "socket=" $NF}'|sort -u|head -4
for p in /sys/class/rtc/rtc*/name /sys/class/rtc/rtc*/hctosys /sys/class/rtc/rtc*/device/power/wakeup /sys/power/suspend_stats/success /sys/power/suspend_stats/fail /sys/class/backlight/ae94000.dsi.0/bl_power;do
 [ ! -r "$p" ] ||printf '%s=%s\n' "$p" "$(cat "$p")"
done
for name in dsme-server timed mce;do echo "$name=$(pidof "$name" || :)";done
id -u defaultuser
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
