#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
tr '\0' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
state(){
 cat /proc/sys/kernel/random/boot_id
 for u in sensorfwd marble-halium-sensor-hal marble-halium-sensor-registry mce;do
 systemctl is-active --quiet "$u" || return 2
 systemctl show "$u" -p MainPID -p NRestarts
 done
 for p in lipstick pulseaudio;do pidof "$p";done
}
old=$(state)
[ "$(cat /sys/class/remoteproc/remoteproc0/name)" = slpi ]
[ "$(cat /sys/class/remoteproc/remoteproc0/state)" = running ]
bb=/usr/libexec/marble-official/busybox
panel=/sys/class/backlight/ae94000.dsi.0/bl_power
w=$(mktemp -d /run/marble-lux.XXXXXXXX)
trap 'cd /; rm -rf -- "$w"' EXIT
cd "$w"
tar -xf "$PROBE"
sha256sum -c ssc.sha256
chmod 711 "$w" lib
chmod 755 ssc-lux lib/*
echo "panel_before=$(cat "$panel")"
rc=0
"$bb" timeout -k 2 15 runuser -u defaultuser -- env LD_LIBRARY_PATH="$PWD/lib" "$PWD/ssc-lux" </dev/null || rc=$?
echo "panel_after=$(cat "$panel")|rc=$rc"
[ "$old" = "$(state)" ]
echo ssc_owners=unchanged
exit "$rc"
