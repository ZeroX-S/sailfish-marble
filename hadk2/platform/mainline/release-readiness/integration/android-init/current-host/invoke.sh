#!/bin/sh
# Enter a disposable mount namespace. Never invoke select.sh or selected.sh.
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
pkg=adaptation-marble-init-policy
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ] ||exit 9
[ "$(findmnt -nr -o FSTYPE --mountpoint /run)" = tmpfs ] ||exit 10
check(){
 [ "$(cat /proc/sys/kernel/random/boot_id)" = 856f0da2-94d5-4992-8d0c-3f636c97665c ] ||return 11
 [ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ] ||return 12
 [ "$(rpm -q "$pkg")" = "$pkg-0.1-1.current1.aarch64" ] ||return 13
 [ "$(cat /sys/class/net/wlan0/carrier)" = 1 ] && [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] ||return 14
 [ "$(lxc-info -n android -pH):$(pidof lipstick):$(pidof mce):$(pidof pulseaudio):$(pidof connmand)" = 1719:14563:306:14532:27294 ] ||return 15
 [ "$(systemctl --failed --no-legend|wc -l)" = 0 ] ||return 16
 rpm -V --noscripts "$pkg" ||return 17
 for n in 1719 14563 306 14532 27294;do awk '{print "proc="$1"|start="$22}' "/proc/$n/stat" ||return 18;done
 sha256sum /run/marble-halium/android.conf /run/marble-halium/hardware-policy/android.conf
 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum
}
prior=$(check)
echo "$prior"
echo "$prior" |grep -Fq 82c6963b1c28a7005d49d6c9f2d8d0d73127ce161eee934176c6b9e3661dd44c
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2600000 ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 900000 ]
for x in /run/mbl-estage.* /run/marble-alscc.*; do [ ! -e "$x" ] && [ ! -L "$x" ] ||exit 19;done
tmp=$(mktemp -d /run/mbl-estage.XXXXXXXX)
case "$tmp" in /run/mbl-estage.????????) ;;*)exit 20;;esac
finish(){
 cd /
 if grep -Fq "$tmp" /proc/self/mountinfo;then echo 'unexpected_mount=1';exit 21;fi
 rm -rf -- "$tmp"
}
trap finish EXIT
cd "$tmp"
"$bb" timeout -k 1 18 taskset -c 0 nice -n 19 tar -xf -
echo "MANIFEST_SHA  inputs.sha256"|sha256sum -c -
"$bb" sha256sum -s -c inputs.sha256
echo "run=RUNID|manifest=MANIFEST_SHA|uptime=$(cut -d' ' -f1 /proc/uptime)|boot=$(cat /proc/sys/kernel/random/boot_id)"
rc=0
"$bb" timeout -k 3 75 taskset -c 0 nice -n 19 unshare --mount --net --ipc --uts --fork --kill-child --propagation private sh lab.sh ||rc=$?
[ ! -e ram/try/view ] ||exit 22
finish
trap - EXIT
[ ! -e "$tmp" ] && [ "$(check)" = "$prior" ] ||exit 23
echo "kgsl_lab=ended|rc=$rc|active_unchanged=1|leftovers=0|audio=11"
exit "$rc"
