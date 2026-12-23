#!/bin/sh
# Passive system check, valid after the added package is staged as well as
# after a user-approved service start. Never starts, reloads or stops services.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
unit=marble-ims-ipv6-policy.service
pkg=adaptation-marble-ims-events
base=/usr/libexec/marble-official/ims/ims-ipv6-policy.sh
candidate=/usr/libexec/marble-idle/ims-ipv6-events
bb=/usr/libexec/marble-official/busybox
for n in /run/marble-ims-pkg.* /run/mbl-ims-wait.* /run/mbl-ims-shadow.* /run/marble-idle.* /run/marble-alscc.*;do
 [ ! -e "$n" ] && [ ! -L "$n" ] ||exit 11
done
rpm -q --qf 'package=%{NEVRA}|%{SHA1HEADER}\n' "$pkg" adaptation-marble-halium-official-std iproute
rpm -V --noscripts "$pkg"
rpm -e --test --noscripts --notriggers "$pkg"
sha256sum "$base" "$candidate" "/usr/lib/systemd/system/$unit.d/80-marble-events.conf"
"$bb" timeout -k 2 14 taskset -c 0 nice -n 19 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' |sort |sha256sum
"$bb" timeout -k 1 4 systemctl show "$unit" -p NeedDaemonReload -p DropInPaths -p NRestarts -p MainPID -p ActiveState -p ExecMainStartTimestampMonotonic
p=$("$bb" timeout -k 1 4 systemctl show "$unit" -p MainPID --value)
[ "$p" -gt 1 ] && [ -f "/proc/$p/cmdline" ]
tr '\000' '\n' < "/proc/$p/cmdline" |awk -v a="$base" -v b="$candidate" '$0==a{old++}$0==b{now++} END{if(old+now!=1)exit 18;print "running="(old?"poller":"event")}'
for srv in marble-halium-modem.service marble-official-ims.service connman.service ofono.service;do
  p=$("$bb" timeout -k 1 3 systemctl show "$srv" -p MainPID --value)
  echo "provider=$srv|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
done
echo "target_route_count=$(ip -o -6 route show table all proto 242 |wc -l)"
echo "target_rule_count=$(ip -o -6 rule show |grep -c 'proto 242' ||:)"
[ -L /media/sdcard ] && [ "$(readlink /media/sdcard)" = /run/media/defaultuser ]
[ ! -e /etc/oneshot.d/0/late/udisks2-symlink-mount-path ] && [ ! -L /etc/oneshot.d/0/late/udisks2-symlink-mount-path ]
echo 'media_alias=canonical|pending=0'
echo "failed_units=$("$bb" timeout -k 2 4 systemctl --failed --no-legend --no-pager|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
