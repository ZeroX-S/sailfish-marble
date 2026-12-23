#!/bin/sh
set -eu
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
grep -Fxq ID=sailfishos /etc/sailfish-release
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(cut -d. -f1 /proc/uptime)" -gt 200 ]
[ "$(findmnt -nro FSTYPE --target /run)" = tmpfs ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
bb=/usr/libexec/marble-official/busybox
for item in /run/mbl-window.* /run/marble-early-log /run/systemd/system/marble-early-log.service /run/marble-alscc.*;do
    [ ! -e "$item" ] && [ ! -L "$item" ] ||exit 12
done
state(){
    echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
    for comm in systemd-journald lipstick pulseaudio mce dsme-server sensorfwd;do
        pid=$(pidof "$comm")
        echo "process=$comm|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
    done
}
before=$(state)
echo "$before"
work=$(mktemp -d /run/mbl-window.XXXXXXXX)
case "$work" in /run/mbl-window.????????) ;;*)exit 30;;esac
finish(){
    rc=$?
    trap - EXIT HUP INT TERM
    cd /
    [ ! -e "$work/view/bin" ] ||exit 83
    rm -rf -- "$work"
    after=$(state) ||rc=85
    echo "$after"
    [ "$before" = "$after" ] && [ ! -e "$work" ] ||rc=86
    [ ! -e /run/marble-early-log ] && [ ! -e /run/systemd/system/marble-early-log.service ] ||rc=87
    echo "clean=$rc|service_change=0|device_boot=0"
    exit "$rc"
}
trap finish EXIT
trap 'exit 91' HUP INT TERM
cd "$work"
echo "run=${work##*/}"
"$bb" timeout -k 2 12 taskset -c 0 nice -n 19 tar -xf -
echo 'MANIFEST_PIN  SHA256SUMS'|sha256sum -c -
"$bb" sha256sum -s -c SHA256SUMS
mkdir view
"$bb" timeout -k 2 28 taskset -c 0 nice -n 19 unshare --mount --net --ipc --pid --fork --kill-child --propagation private sh ./view.sh
