#!/bin/sh
# QtSensors on a normal account. No screen wake or app activation.
set -eu
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
bb=/usr/libexec/marble-official/busybox
power=/sys/class/backlight/ae94000.dsi.0/bl_power
p=$(pidof sensorfwd)
ui=$(pidof lipstick)
echo "sensorfwd=$p|display_before=$(cat "$power")"
d=$(mktemp -d /run/marble-qt-read.XXXXXXXX);trap 'rm -rf -- "$d"' EXIT
install -m755 "$PROBE" "$d/read"
chmod 0711 "$d"
"$bb" timeout -k 2 16 runuser -u defaultuser -- env LC_ALL=C XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$d/read" </dev/null
[ "$p" = "$(pidof sensorfwd)" ] && [ "$ui" = "$(pidof lipstick)" ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
echo "sensorfwd=$p|display_after=$(cat "$power")"
