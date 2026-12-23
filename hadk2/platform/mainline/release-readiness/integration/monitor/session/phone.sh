#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
mode=$1
boot=717ffe79-92d6-44ea-80ed-e52a7fd3abc7
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] && [ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2000000 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
bb=/usr/libexec/marble-official/busybox
for name in /run/marble-power-cycle.* /run/marble-alscc.* /run/marble-stage-mon.*;do [ ! -e "$name" ];done
state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|system_bus=$(stat -c %d:%i /run/dbus/system_bus_socket)"
 for app in lipstick mce dsme-server sensorfwd pulseaudio;do
    pid=$(pidof "$app");echo "app=$app|pid=$pid|start=$(awk '{print $22}' /proc/$pid/stat)"
 done
 echo "sleeps=$(cat /sys/power/suspend_stats/success)|fail=$(cat /sys/power/suspend_stats/fail)"
 for n in battery_temperature core_temperature estimate_surface_temperature;do
    "$bb" timeout -k 1 4 busctl --system --timeout=2 --auto-start=no call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager "$n"|sed "s/^/$n=/"
 done
 sha256sum /usr/lib64/dsme/marble-thermal.so
}
sha256sum -c - <<'CHECK'
53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225  /usr/lib64/dsme/marble-thermal.so
89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8  /usr/sbin/dsme-server
e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748  /usr/lib64/dsme/iphb.so
CHECK
pre=$(state);echo "$pre"
work=$(mktemp -d /run/marble-power-cycle.XXXXXXXX)
case "$work" in /run/marble-power-cycle.????????) ;;*)exit 17;;esac
echo "transaction=${work##*/}|mode=$1"
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 [ ! -e "$work/private/usr" ] ||exit 78
 rm -rf -- "$work"
 post=$(state)
 echo "$post"
 [ ! -e "$work" ] && [ "$pre" = "$post" ] ||exit 79
 echo "cleaned=yes|scope=private|status=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 3' HUP INT TERM
cd "$work"
"$bb" timeout -k 1 10 tar -xf -
echo 'PIN  receipt'|sha256sum -c -
sha256sum -c receipt
"$bb" timeout -k 2 125 unshare --mount --propagation private --net --ipc --uts --pid --fork --kill-child /bin/sh "$work/enter.sh" "$mode"
