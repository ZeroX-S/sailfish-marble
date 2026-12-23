#!/bin/sh
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(rpm -q --qf '%{SHA1HEADER}' adaptation-marble-halium-official-std)" = 6fc61595958d909dc705e1f434808c26df06502a ]
echo 'd614b8487267af36491beae84fa9a3e6b31de0fe1b33e248e9f7a72db67f9c9d  /usr/lib64/libsystemd.so.0'|sha256sum -c -
bb=/usr/libexec/marble-official/busybox
local_owners(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|android=$(lxc-info -n android -pH)"
 for app in lipstick pulseaudio mce dsme-server sensorfwd usb_moded;do
  p=$(pidof "$app") || return 1
  echo "identity=$app|pid=$p|ticks=$(awk '{print $22}' "/proc/$p/stat")"
 done
 for name in marble-ims-ipv6-policy marble-halium-modem marble-halium-camera marble-halium-vibrator marble-official-ims marble-official-gnss marble-halium-wlan-station connman ofono;do
  props=$(systemctl show "$name.service" -p NRestarts -p ActiveState -p MainPID)
  p=$(echo "$props"|sed -n 's/^MainPID=//p')
  [ "$p" -gt 1 ] && echo "$props"|grep -Fxq ActiveState=active && echo "$props"|grep -Fxq NRestarts=0 ||return 1
  echo "owner=$name|pid=$p|ticks=$(awk '{print $22}' "/proc/$p/stat")"
 done
 echo "rules=$(ip -o -6 rule show|grep -c 'proto 242'||:)|routes=$(ip -o -6 route show table all proto 242|wc -l)"
 echo "failed=$(systemctl --no-legend --failed|wc -l)"
}
initial=$(local_owners)
echo "$initial"
d=$(mktemp -d /run/mbl-sup.XXXXXXXX)
case "$d" in /run/mbl-sup.????????) ;; *)exit 51;;esac
cd "$d"
echo "run=${d##*/}"
reap(){ :; }
done_test(){
 rc=$?
 trap - EXIT INT HUP TERM
 reap ||rc=70
 cd /
 rm -rf -- "$d" ||rc=71
 [ ! -e "$d" ] && [ "$(local_owners)" = "$initial" ] ||rc=72
 echo "cleanup=$rc|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|end=$(cat /proc/sys/kernel/random/boot_id)"
 exit "$rc"
}
trap done_test EXIT
trap 'exit 56' HUP INT TERM
