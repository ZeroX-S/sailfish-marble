#!/bin/sh
# One target only. No service, distribution or device mode changes.
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
bb=/usr/libexec/marble-official/busybox
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "a7e1beb47cd4a6775204ef710b8241d7793d91f38c0f96656c04b2f3df4e9d26  $bb" |sha256sum -c - >/dev/null
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(rpm -q adaptation-marble-dsme-temperature)" = adaptation-marble-dsme-temperature-0.1-1.current2.aarch64 ]
[ "$(findmnt -nr -o FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 7100000 ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 3500000 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 345 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)" -ge 60 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(lxc-info -n android -pH)" = 1445 ]
for x in gcc cc1 cc1plus g++ rpmbuild make ninja;do if pidof "$x" >/dev/null;then exit 11;fi;done
for n in /run/mbl-rpm9.* /run/mbl-image9.* /run/marble-light-package.* /run/marble-alscc.* /marble-trial9;do
 [ ! -e "$n" ] && [ ! -L "$n" ] ||exit 12
done
live_state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|container=$(lxc-info -n android -pH)"
 for n in lipstick pulseaudio mce dsme-server sensorfwd systemd-journald usb_moded;do
  p=$(pidof "$n")
  echo "process=$n|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
 done
 "$bb" timeout -k 1 10 taskset -c 0 nice -n 19 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' |sort|sha256sum
}
before=$(live_state)
echo "$before"
echo "$before"|grep -Fxq '4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3  -'
