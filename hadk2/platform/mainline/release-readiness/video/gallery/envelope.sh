#!/bin/sh
# Isolated indexing with an ephemeral home. Do not contact an active tracker.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(uname -r)" = 7.2.8 ] && [ "$(id -u)" = 0 ]
[ "$(findmnt -n -o FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 300000 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 1800000 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
for spot in /run/marble-photo.* /run/marble-gpu.* /run/marble-alscc.*;do [ ! -e "$spot" ] && [ ! -L "$spot" ];done
bb=/usr/libexec/marble-official/busybox
state(){
 [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
 [ "$(pidof lipstick)" = 14607 ] && [ "$(pidof localsearch-3)" = 16571 ]
 echo "$1=$(cat /proc/sys/kernel/random/boot_id)|index=$(awk '{print $22}' /proc/16571/stat)|desktop=$(awk '{print $22}' /proc/14607/stat)|power=4|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
}
state begin
work=$(mktemp -d /run/marble-photo.XXXXXXXX)
case "$work" in /run/marble-photo.????????) ;;*)exit 24;;esac
trap 'cd /; if [ ! -e "$work/isolated/usr/bin" ];then rm -rf -- "$work";fi' EXIT
cd "$work"
mkdir pictures
# ATTACH
sha256sum -c local.sha256
# PRIVATE RPM
rc=0
"$bb" timeout -k 2 51 taskset -c 0 nice -n 19 unshare --mount --net --ipc --uts --pid --fork --kill-child --propagation private sh ./private.sh || rc=$?
# UNDO RPM
cd /
[ ! -e "$work/isolated/usr/bin" ] ||exit 37
rm -rf -- "$work"
[ ! -e "$work" ]
trap - EXIT
state end
echo "cleanup=confirmed|rc=$rc"
exit "$rc"
