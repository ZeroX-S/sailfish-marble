#!/bin/sh
# Bounded registry and unattached wl_shm lifetimes. No GPU drawing.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
grep -Fxq ID=sailfishos /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
bl=/sys/class/backlight/ae94000.dsi.0/bl_power
gpu=/sys/class/kgsl/kgsl-3d0/device/power/runtime_status
s=/run/display/wayland-0
[ "$(stat -c %u "$s")" = 100000 ] && [ -S "$s" ] && [ ! -L "$s" ]
[ "$(id -u defaultuser)" = 100000 ] && [ "$(pidof lipstick)" = 14607 ]
[ "$(cat "$bl")" = 4 ] && [ "$(cat "$gpu")" = suspended ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(findmnt -nro FSTYPE --target /run)" = tmpfs ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
echo '2e5c5aa6bf2c0ddaca34d43965d6fa4a3001c81923dc0ea793a1e4660654775c  '"$PROBE"|sha256sum -c -
live(){
    echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lipstick=$(pidof lipstick)|start=$(awk '{print $22}' /proc/14607/stat)"
    echo "bl_power=$(cat "$bl")|gpu=$(cat "$gpu")|socket=$(stat -c %d:%i "$s")"
}
before=$(live)
echo "$before"
work=$(mktemp -d /run/mbl-proto.XXXXXXXX)
case "$work" in /run/mbl-proto.????????) ;; *) exit 31;;esac
finish(){
    rc=$?
    trap - EXIT HUP INT TERM
    cd /
    rm -rf -- "$work"
    after=$(live) ||rc=80
    echo "$after"
    [ "$before" = "$after" ] && [ ! -e "$work" ] ||rc=81
    echo "clean=$rc"
    exit "$rc"
}
trap finish EXIT
trap 'exit 90' HUP INT TERM
cd "$work"
echo "run=${work##*/}"
cp "$PROBE" client
chmod 755 client
mkdir runtime
chown defaultuser runtime
chmod 711 "$work"
"$bb" timeout -k 1 8 taskset -c 0 nice -n 19 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C HOME="$work/runtime" XDG_RUNTIME_DIR="$work/runtime" EGL_PLATFORM=wayland MARBLE_SERVER_PID=14607 "$work/client" registry
