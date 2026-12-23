#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
bb=/usr/libexec/marble-official/busybox
for n in marble-ims-ipv6-policy marble-halium-modem marble-halium-vibrator marble-halium-camera marble-official-ims marble-official-gnss;do
 "$bb" timeout -k 1 4 systemctl show "$n.service" -p MainPID -p NRestarts -p FragmentPath -p DropInPaths -p TasksCurrent -p CPUUsageNSec -p Result -p ActiveState -p SubState -p WatchdogUSec
 unit=/etc/systemd/system/$n.service
 if [ -f "$unit" ];then sha256sum "$unit";grep -E '^Exec(Start|StopPost)=' "$unit";fi
done
base=/usr/libexec/marble-official
for f in "$base"/ims/ims-ipv6-policy.sh "$base"/marble-halium-modem/modem-start "$base"/marble-halium-vibrator/start "$base"/marble-halium-camera/start;do
 if [ -f "$f" ];then sha256sum "$f";rpm -qf "$f";fi
done
r=/run/marble-ims-ipv6-policy
for file in desired current;do
 if [ -f "$r/$file" ];then echo "state=$file|entries=$(wc -l < "$r/$file")";fi
done
echo "journals=$(find "$r" -maxdepth 1 -type f -name 'owned-*' |wc -l)"
echo "rules=$(ip -6 rule show protocol 242 |wc -l)"
echo "routes=$(ip -6 route show table all proto 242 |wc -l)"
echo "eligible_rmnet=$(ip -o -6 addr show up scope global | awk '$2~/^rmnet_data[0-9]+$/&&$4!~/^fe80:/&&$0!~/ (tentative|dadfailed)( |$)/ {n++}END{print n+0}')"
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temperature=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
