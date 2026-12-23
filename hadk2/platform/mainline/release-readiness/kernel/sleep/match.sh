#!/bin/sh
# Read package identities only. No power requests or configuration changes.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
p=$(pidof mce)
echo "mce_pid=$p"
sha256sum /proc/"$p"/exe /usr/lib64/mce/modules/cpu-keepalive.so
observed=$(awk '$6=="/usr/lib64/mce/modules/cpu-keepalive.so"{print $5}' /proc/"$p"/maps|sort -u)
expected=$(stat -Lc %i /usr/lib64/mce/modules/cpu-keepalive.so)
[ "$observed" = "$expected" ] || exit 4
echo "mce_loaded=yes|inode=$observed"
for n in /sys/power/suspend_stats/success /sys/power/suspend_stats/fail;do echo "read=$n|$(cat "$n")";done
echo "failed=$(systemctl --failed --no-legend|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
