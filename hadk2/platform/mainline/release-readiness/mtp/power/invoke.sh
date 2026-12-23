#!/bin/sh
# One short build in a private, bounded RAM filesystem on SFOS ARM64.
# Only the input archive is staged by the pinned SSH data transfer.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u)" -eq 0 ] && [ "$(uname -r)" = 7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
[ "$b" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2600000 ]
[ "$(findmnt -n -o FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 1500000 ]
bb=/usr/libexec/marble-official/busybox
temp=/sys/class/power_supply/qcom-battmgr-bat/temp
[ "$(cat "$temp")" -lt 370 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)" -ge 50 ]
work=$(mktemp -d /run/marble-usbcc.XXXXXXXX)
case "$work" in /run/marble-usbcc.????????) ;; *)exit 41;;esac
trap 'cd /; rm -rf -- "$work"' EXIT
cd "$work"
echo "boot=$b"
echo "before_temp=$(cat "$temp")"
echo "production_pid=$(pidof usb_moded)"
"$bb" timeout -k 3 75 tar -xf -
echo 'MANIFEST_PIN  inputs.sha256' |sha256sum -c -
"$bb" sha256sum -s -c inputs.sha256
echo 'input_archive=verified'
rc=0
"$bb" timeout -k 2 85 taskset -c 0 nice -n 18 unshare --mount --net --ipc --uts --pid --fork --kill-child --propagation private sh ./inside.sh || rc=$?
[ ! -e root/usr/bin/gcc ] && [ ! -e root/lib64/libc.so.6 ] && [ ! -e root/tree ] || { trap - EXIT;exit 95; }
if [ "$rc" = 0 ];then
 for file in usb_moded usb_modes.rpm;do
  if [ -s "$file" ];then
   [ ! -L "$file" ] && [ "$(wc -c < "$file")" -lt 400000 ]
   echo "output_begin=$file"
   base64 "$file"
   echo "output_end=$file"
   sha256sum "$file"
  fi
 done
fi
cd /
rm -rf -- "$work"
trap - EXIT
[ ! -e "$work" ]
echo "after_temp=$(cat "$temp")"
echo "final_pid=$(pidof usb_moded)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
echo "private_build_cleaned=yes|rc=$rc"
exit "$rc"

