#!/bin/sh
# Copy the registered headers only. No system install or erase operation.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 6000000 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(lxc-info -n android -pH)" = 1445 ]
for p in /run/mbl-rpm9.* /run/marble-alscc.* /run/marble-light-package.* /run/mbl-pair9.* /usr/share/marble-init-policy /run/marble-halium/hardware-policy;do
    [ ! -e "$p" ] && [ ! -L "$p" ] ||exit 3
done
for name in cc1 cc1plus gcc g++ make ld rpmbuild ninja;do if pidof "$name" >/dev/null;then exit 4;fi;done
state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|android=$(lxc-info -n android -pH)"
 for name in lipstick mce pulseaudio sensorfwd dsme-server usb_moded systemd-journald;do
    p=$(pidof "$name")
    echo "process=$name|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
 done
 /usr/libexec/marble-official/busybox timeout -k 2 15 taskset -c 0 nice -n 19 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' |sort|sha256sum
}
before=$(state);echo "$before"
echo "$before" |grep -Fxq '4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3  -'
space=$(mktemp -d /run/mbl-rpm9.XXXXXXXX)
case "$space" in /run/mbl-rpm9.????????) ;; *)exit 5;;esac
echo "run=${space##*/}"
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 [ ! -e "$space/ram/pkg" ] ||exit 72
 rmdir "$space/ram" ||rc=73
 rm -f "$space/recipe"
 rmdir "$space" ||rc=74
 after=$(state) ||rc=75
 echo "$after"
 [ "$after" = "$before" ] && [ ! -e "$space" ] ||rc=76
 [ ! -e /usr/share/marble-init-policy ] && [ ! -e /run/marble-halium/hardware-policy ] ||rc=77
 echo "cleanup=$rc|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
 if [ "$rc" = 0 ];then echo "sailfish_test=ready|run=${space##*/}|scope=rpm-tmpfs|live_changes=0";fi
 exit "$rc"
}
trap finish EXIT
trap 'exit 90' HUP INT TERM
mkdir "$space/ram"
cat > "$space/recipe" <<'ROOT9'
TRIAL_TRANSACTION
ROOT9
/usr/libexec/marble-official/busybox timeout -k 5 302 taskset -c 0 nice -n 19 unshare --mount --net --ipc --propagation private --fork --kill-child sh "$space/recipe" "$space"
