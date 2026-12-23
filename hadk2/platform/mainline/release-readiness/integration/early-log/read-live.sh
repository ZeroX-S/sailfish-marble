#!/bin/sh
# Single late-boot readback, no hooks, journal reconfiguration or KMSG writes.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(stat -c '%t:%T' /dev/kmsg)" = 1:b ]
[ "$(cut -d. -f1 /proc/uptime)" -gt 200 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ ! -e /run/marble-early-log ] && [ ! -e /run/systemd/system/marble-early-log.service ]
bb=/usr/libexec/marble-official/busybox
echo "7d34e52527f4242472bd38e99c56b77b01408ae16233e4fdc9bfa6ff2daac804  $PROBE" |sha256sum -c -
identity(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
 for comm in systemd-journald lipstick pulseaudio mce dsme-server sensorfwd;do
    pid=$(pidof "$comm")
    echo "process=$comm|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
 done
}
initial=$(identity)
echo "$initial"
echo "run=$(basename "$(dirname "$PROBE")")"
for part in begin switch follow;do
 "$bb" timeout -k 1 4 taskset -c 0 nice -n 19 "$PROBE" "$part"
 sleep .35
done
after=$(identity)
echo "$after"
[ "$initial" = "$after" ]
echo 'sample=complete|activation=0|boot_observed=0'
