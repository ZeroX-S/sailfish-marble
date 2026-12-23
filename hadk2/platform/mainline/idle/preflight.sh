#!/bin/sh
# Current kernel and exact std19 only; no service is changed in this stage.
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
[ "$(id -u):$(uname -r)" = 0:7.2.8 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(rpm -q adaptation-marble-halium-official-std)" = adaptation-marble-halium-official-std-0.1-19.aarch64 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
unit=marble-ims-ipv6-policy.service
pkg=adaptation-marble-ims-events
target=/usr/libexec/marble-idle/ims-ipv6-events
drop=/usr/lib/systemd/system/$unit.d/80-marble-events.conf
stock=/usr/libexec/marble-official/ims/ims-ipv6-policy.sh
bb=/usr/libexec/marble-official/busybox
[ ! -L "$stock" ] && [ ! -L "/etc/systemd/system/$unit" ]
echo "3b5a17d5d578319ca2a0aad8a7a1e0b1d96ec0ccf04a8be011c93e383b384464  $stock
38fb0a54691387594cab827d4470bf9a0ebb34bc0811edc77188eba19c96d98c  /etc/systemd/system/$unit
3641f2398a8312c023cadfff6226094842044fd01ff6b24fff8d8698edc21c80  /usr/sbin/ip" |"$bb" sha256sum -s -c -
system_status(){ "$bb" timeout -k 1 3 systemctl show "$1" -p "$2" --value; }
active(){
 [ "$(system_status "$1" ActiveState)" = active ] && [ "$(system_status "$1" NRestarts)" = 0 ]
}
services(){
 for name in marble-halium-modem.service marble-official-ims.service ofono.service connman.service;do
    active "$name" ||exit 12
    p=$(system_status "$name" MainPID)
    [ "$p" -gt 1 ]
    echo "provider=$name|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
 done
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lipstick=$(pidof lipstick)|pulse=$(pidof pulseaudio)"
}
policy(){
 active "$unit" ||return 1
 p=$(system_status "$unit" MainPID)
 [ "$p" -gt 1 ] ||return 1
 echo "policy_pid=$p|ticks=$(awk '{print $22}' /proc/"$p"/stat)"
}
# Keep addresses off the host. Compare policy coverage against the real kernel.
covered(){
 (
 cd /run/marble-ims-ipv6-policy
 count=0
 for rec in owned-*;do
  [ -f "$rec" ] ||continue
  [ ! -L "$rec" ] ||exit 1
  read -r dev tbl pref address < "$rec" ||exit 1
  case "$dev" in rmnet_data[0-9]*) ;;*)exit 1;;esac
  ip -6 rule show pref "$pref"|awk -v a="$address" -v t="$tbl" '$2=="from"&&$3==a&&$4=="lookup"&&$5==t&&$6=="proto"&&$7==242{n++}END{exit n!=1}' ||exit 1
  ip -6 route show table "$tbl" proto 242|awk -v d="$dev" '$1=="default"&&$2=="dev"&&$3==d{n++}END{exit n!=1}' ||exit 1
  count=$((count+1))
 done
 n=$(ip -o -6 addr show up scope global |awk '$2~/^rmnet_data[0-9]+$/&& $0!~/ (tentative|dadfailed)( |$)/{n++}END{print n+0}')
 m=$(ip -o -6 rule show |awk '/proto 242/{n++}END{print n+0}')
 [ "$count" = "$n" ] && [ "$m" = "$count" ] ||exit 1
 echo "active_policy=$n|matched=$count"
 )
}
image_hash(){
 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' |LC_ALL=C sort |sha256sum |cut -d' ' -f1
}
before=$(services)
start=$(policy)
snapshot=$(covered)
echo "$before"
echo "$start"
echo "$snapshot"
