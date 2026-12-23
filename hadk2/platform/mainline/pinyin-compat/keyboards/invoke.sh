#!/bin/sh
# Bounded upload. Mount and PID isolation lasts only for the child transaction.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
ulimit -c 0
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ] ||exit 30
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$boot" = 361a4524-f25c-4ebe-bd66-08807873c80c ]
[ "$(findmnt -nr -o FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2600000 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
for d in /run/mbl-keys.* /run/marble-alscc.*;do [ ! -e "$d" ] && [ ! -L "$d" ] ||exit 32;done
bb=/usr/libexec/marble-official/busybox
report(){
 [ "$(pidof lipstick):$(pidof maliit-server):$(pidof connmand):$(pidof pulseaudio)" = 14335:15985:5869:14311 ] ||return 33
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power):$(cat /sys/class/net/wlan0/carrier)" = 4:1 ] ||return 34
 [ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ] ||return 35
 rpm -V --noscripts adaptation-marble-pinyin-compat jolla-keyboard jolla-keyboard-keypad jolla-keyboard-layout-chinese jolla-keyboard-layout-western ||return 36
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|headers=$(rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum|cut -c1-64)|ime=$(awk '{print $22}' /proc/15985/stat)|panel=4|audio=11"
}
prior=$(report)
[ "$prior" = "boot=$boot|headers=3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e|ime=4677|panel=4|audio=11" ]
echo "$prior"
work=$(mktemp -d /run/mbl-keys.XXXXXXXX)
case "$work" in /run/mbl-keys.????????) ;;*) exit 37;;esac
finish(){
 cd /
 if grep -Fq "$work" /proc/self/mountinfo;then echo 'temporary_mount=unexpected';exit 38;fi
 rm -rf -- "$work"
}
trap finish EXIT
cd "$work"
"$bb" timeout -k 2 22 taskset -c 0 nice -n 19 tar -xf -
echo 'MANIFEST_SHA  inputs.sha256'|sha256sum -c -
"$bb" sha256sum -s -c inputs.sha256
echo "inputs=MANIFEST_SHA|mode=MODE_SELECTED|tag=RUN_TAG|at=$(cut -d' ' -f1 /proc/uptime)"
mnt=$(readlink /proc/self/ns/mnt)
rc=0
"$bb" timeout -k 2 46 taskset -c 0 nice -n 19 unshare --mount --net --ipc --uts --pid --fork --kill-child --propagation private sh ./lab.sh "$mnt" MODE_SELECTED ||rc=$?
[ "$(readlink /proc/self/ns/mnt)" = "$mnt" ] && [ ! -e "$work/root/run/editor" ] ||exit 39
finish
trap - EXIT
[ ! -e "$work" ] && [ "$(report)" = "$prior" ] ||exit 40
echo "keyboard_lab=ended|rc=$rc|production=unchanged|remaining=0"
exit "$rc"
