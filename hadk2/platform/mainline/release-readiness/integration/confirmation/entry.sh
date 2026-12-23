#!/bin/sh
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
bb=/usr/libexec/marble-official/busybox
unit=marble-ab-mark-successful.service
for p in /run/mbl-hold.* /run/marble-alscc.* /etc/systemd/system/"$unit".d/99-offline-trial.conf;do
    [ ! -e "$p" ] && [ ! -L "$p" ] ||exit 11
done
state(){
    echo "boot=$(cat /proc/sys/kernel/random/boot_id)|android=$(lxc-info -n android -pH)"
    sha256sum "/etc/systemd/system/$unit" /run/marble-halium/android.conf
    systemctl show "$unit" -p ActiveState -p ExecMainStartTimestampMonotonic -p DropInPaths -p NRestarts
    for p in mce hwservicemanager sensorfwd usb_moded dsme-server pulseaudio lipstick;do
        pid=$(pidof "$p")
        echo "process=$p|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
    done
}
before=$(state)
echo "$before"
echo "ARCHIVE_SHA  $PROBE" |sha256sum -c -
space=$(mktemp -d /run/mbl-hold.XXXXXXXX)
case "$space" in /run/mbl-hold.????????) ;;*)exit 12;;esac
cleanup(){
    rc=$?
    trap - EXIT HUP INT TERM
    cd /
    [ ! -e "$space/view/bin" ] && [ ! -e "$space/view/trial" ] ||exit 80
    rm -rf "$space"
    after=$(state) ||rc=81
    echo "$after"
    [ "$before" = "$after" ] && [ ! -e "$space" ] ||rc=82
    [ ! -e /etc/systemd/system/"$unit".d/99-offline-trial.conf ] ||rc=83
    echo "cleanup=$rc|service_change=0"
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 90' HUP INT TERM
cd "$space"
echo "run=${space##*/}"
tar -xf "$PROBE"
"$bb" sha256sum -s -c SHA256SUMS
mkdir view
"$bb" timeout -k 2 26 taskset -c 0 nice -n 19 unshare --mount --net --ipc --pid --fork --kill-child --propagation private sh ./view.sh
