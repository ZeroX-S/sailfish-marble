#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2200000 ]
bb=/usr/libexec/marble-official/busybox
state(){
 [ ! -e /usr/libexec/marble-policy-launch ] && [ ! -e /usr/bin/systemd-analyze ] ||return 1
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)|desktop=$(pidof lipstick)|audio=$(pidof pulseaudio)"
 systemctl show droid-hal-init -p MainPID -p ActiveState -p NRestarts
 sha256sum /usr/libexec/marble-official/start-android /run/marble-halium/android.conf
}
for p in /run/mbl-estage.* /run/marble-unit-proof.* /run/marble-light-package.* /run/marble-alscc.*;do [ ! -e "$p" ];done
before=$(state)
echo "$before"
w=$(mktemp -d /run/marble-unit-proof.XXXXXXXX)
case "$w" in /run/marble-unit-proof.????????) ;;*)exit 71;;esac
trap 'rmdir "$w"' EXIT
cg=$(awk -F: '$1=="0" && $2==""{print $3}' /proc/self/cgroup)
case "$cg" in /user.slice/user-0.slice/session-c*.scope) ;;*)exit 46;;esac
parent=/sys/fs/cgroup$cg
[ "$(stat -f -c %t "$parent")" = 63677270 ] && [ "$(findmnt -nro FSTYPE --target "$parent")" = cgroup2 ] ||exit 47
child=$parent/${w##*/}
[ ! -e "$child" ] && [ ! -L "$child" ] ||exit 48
own=0
end(){
 rc=$?
 trap - EXIT
 cd /
 [ ! -e "$w/root/usr" ] ||exit 72
 if [ "$own" = 1 ];then
   count=0
   while [ "$count" -le 10 ];do
      grep -Fxq 'populated 0' "$child/cgroup.events" && break
      sleep .1;count=$((count+1))
   done
   grep -Fxq 'populated 0' "$child/cgroup.events" ||exit 78
   if [ -d "$child/init.scope" ];then rmdir "$child/init.scope";fi
   rmdir "$child"
   [ ! -e "$child" ] ||exit 79
   echo 'test_cgroup=removed|populated=0'
 fi
 rm -rf -- "$w"
 [ "$before" = "$(state)" ] && [ ! -e "$w" ] ||rc=73
 echo "cleanup=$rc|live=unchanged"
 exit "$rc"
}
trap end EXIT
cd "$w"
"$bb" timeout -k 1 8 tar -xf -
echo 'PIN  SHA256SUMS' |sha256sum -c -
sha256sum -c SHA256SUMS
sha256sum -c hardware.sha256
[ "$(rpm -qp --qf '%{NEVRA}' analyze.rpm)" = systemd-analyze-238+git27-1.17.1.jolla.aarch64 ]
[ "$(rpm -q systemd)" = systemd-238+git27-1.17.1.jolla.aarch64 ]
mkdir "$child"
own=1
[ -z "$(cat "$child/cgroup.procs")" ] ||exit 49
"$bb" timeout -k 2 35 sh -c '
    set -eu
    echo $$ > "$1/cgroup.procs"
    grep -Fxq "$$" "$1/cgroup.procs"
    exec unshare --mount --ipc --net --uts --pid --cgroup --fork --kill-child --propagation private sh private.sh "$1"
' test "$child"
