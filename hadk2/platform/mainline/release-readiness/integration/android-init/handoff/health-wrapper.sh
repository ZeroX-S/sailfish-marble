#!/bin/sh
# Only the bounded test process can see the private binderfs and temporary root.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = '0:7.2.8' ]
tr '\000' '\n' </proc/device-tree/compatible | grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 3000000 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
for f in /run/mbl-health.* /run/marble-alscc.* /run/marble-usbcc.*;do [ ! -e "$f" ] ||exit 7;done
bb=/usr/libexec/marble-official/busybox
g=$(lxc-info -n android -pH)
[ "$g" = 1445 ] && [ "$(cat "/proc/$g/comm")" = init ] ||exit 8
echo "INPUT_SHA  $PROBE" |sha256sum -c -
state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
 for n in binder hwbinder vndbinder;do stat -Lc "live=$n|node=%t:%T|mount=%d|ino=%i" "/dev/$n";done
 for n in hwservicemanager mce dsme-server sensorfwd usb_moded lipstick pulseaudio;do
  p=$(pidof "$n")
  echo "process=$n|pid=$p|start=$(awk '{print $22}' "/proc/$p/stat")"
 done
 echo "display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 echo "failed=$(systemctl --failed --no-legend|wc -l)"
 echo "droid_hal=$(systemctl show droid-hal-init -p MainPID -p ActiveState -p NRestarts|tr '\n' '|')"
 echo "gnss=$(systemctl show marble-official-gnss -p MainPID -p ActiveState -p NRestarts|tr '\n' '|')"
}
before=$(state);echo "$before"
[ "$(pidof hwservicemanager)" != "" ]
w=$(mktemp -d /run/mbl-health.XXXXXXXX)
case "$w" in /run/mbl-health.????????) ;;*)exit 20;;esac
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 [ ! -e "$w/lab/root" ] ||exit 71
 rm -rf -- "$w" ||rc=72
 [ ! -e "$w" ] ||rc=73
 after=$(state) ||rc=74
 echo "$after"
 [ "$before" = "$after" ] ||rc=75
 echo "battery_end=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 61' HUP INT TERM
cd "$w"
echo "run=$(basename "$w")"
echo "battery_begin=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
"$bb" timeout -k 2 35 taskset -c 0 nice -n 19 unshare --mount --net --ipc --uts --pid --fork --kill-child --propagation private sh ./view.sh "$g" HEALTH_CASE
