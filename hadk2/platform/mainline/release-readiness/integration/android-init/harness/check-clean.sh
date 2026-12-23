#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
for path in /run/mbl-estage.* /sys/fs/cgroup/lxc.*.marble-view-* /run/lxc/marble-view-* /run/marble-halium/hardware-policy /usr/share/marble-init-policy;do
 if [ -e "$path" ] || [ -L "$path" ];then echo "retained=$path";fi
done
awk '$5 ~ /mbl-estage|hardware-policy|marble-view-/ {n++} END {print "outside_mounts="n+0}' /proc/self/mountinfo
stat -c 'stage=%n|mode=%u:%g:%a' /run/marble-halium /run/marble-halium/root
sha256sum /run/marble-halium/android.conf /usr/libexec/marble-official/start-android
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(systemctl --failed --no-legend|wc -l)"
echo "android=$(lxc-info -n android -pH)|state=$(lxc-info -n android -sH)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
