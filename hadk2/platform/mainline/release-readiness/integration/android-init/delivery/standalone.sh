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
for job in /run/marble-light-package.* /run/marble-alscc.* /run/mbl-estage.* /usr/share/marble-init-policy /run/marble-halium/hardware-policy;do
 [ ! -e "$job" ] && [ ! -L "$job" ] ||exit 7
done
state(){
    echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
    for p in lipstick pulseaudio mce sensorfwd usb_moded hwservicemanager dsme-server;do
        pid=$(pidof "$p")
        echo "process=$p|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
    done
    sha256sum /run/marble-halium/android.conf /usr/libexec/marble-official/start-android
}
[ "$(lxc-info -n android -pH)" = 1445 ]
echo "ARCHIVE_SHA  $PROBE"|sha256sum -c -
before=$(state)
echo "$before"
outer=$(mktemp -d /run/mbl-estage.XXXXXXXX)
case "$outer" in /run/mbl-estage.????????) ;;*)exit 8;;esac
finish(){
    rc=$?
    trap - EXIT HUP INT TERM
    cd /
    [ ! -e "$outer/ram/board" ] ||exit 73
    rm -rf -- "$outer"
    after=$(state) ||rc=75
    echo "$after"
    [ "$before" = "$after" ] ||rc=76
    [ ! -e "$outer" ] && [ ! -e /run/marble-halium/hardware-policy ] ||rc=77
    echo "cleanup=$rc|activated=0|host_config_changed=0"
    exit "$rc"
}
trap finish EXIT
trap 'exit 90' HUP INT TERM
cd "$outer"
echo "run=${outer##*/}"
tar -xf "$PROBE"
"$bb" sha256sum -s -c SHA256SUMS
mkdir ram
"$bb" timeout -k 2 64 taskset -c 0 nice -n 19 unshare --mount --net --ipc --propagation private --fork --kill-child sh -eu -c '
    bb=/usr/libexec/marble-official/busybox
    mount --make-rprivate /
    mount -t tmpfs -o mode=0700,size=16m,nodev,nosuid tmpfs ram
    echo "isolation=cpu0|nice=19|net=lo|tmpfs_mib=16"
    mkdir -p ram/board/usr/libexec/marble-official
    cp "$bb" ram/board/usr/libexec/marble-official/
    cp -R parts/. ram/board/
    rpm -K --nosignature policy.rpm
    rpm -qp --qf "payload=%{NEVRA}|%{SHA1HEADER}\n" policy.rpm
    rpm2cpio policy.rpm > ram/contents
    (cd ram/board; "$bb" cpio -idu < ../contents)
    sh ./exercise.sh "$PWD/ram/try" "$PWD/ram/board"
'
