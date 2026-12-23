#!/bin/sh
# A screen-on test starts only when the user wakes the display. Nothing
# changes sysfs or requests a wake. Raw light only, no camera or microphone.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\0' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo boot=$(cat /proc/sys/kernel/random/boot_id)
power=/sys/class/backlight/ae94000.dsi.0/bl_power
bb=/usr/libexec/marble-official/busybox
ids() {
 for name in sensorfwd mce pulseaudio lipstick;do pidof "$name" || return 1;done
 for svc in marble-halium-sensor-hal marble-halium-sensor-registry;do
  systemctl is-active --quiet "$svc" || return 1
  systemctl show "$svc" -p MainPID -p NRestarts
 done
}
old=$(ids)
w=$(mktemp -d /run/marble-als-compare.XXXXXXXX)
trap 'cd /;rm -rf -- "$w"' EXIT
cd "$w"
tar -xf "$PROBE"
sha256sum -c ssc.sha256
chmod 711 "$w" lib
chmod 755 lib/* qt-sensors ssc-lux
for i in $(seq 1 126); do
 if [ "$(cat "$power")" = 0 ]; then break;fi
 sleep 1
done
[ "$old" = "$(ids)" ]
if [ "$(cat "$power")" != 0 ];then echo 'screen_on_window=unavailable';exit 0;fi
echo "screen_on_window=detected|uptime=$(cut -d' ' -f1 /proc/uptime)"
"$bb" timeout -k 1 19 runuser -u defaultuser -- env LC_ALL=C XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$PWD/qt-sensors" >qt 2>&1 </dev/null &
q=$!
"$bb" timeout -k 1 19 runuser -u defaultuser -- env LC_ALL=C LD_LIBRARY_PATH="$PWD/lib" "$PWD/ssc-lux" >raw 2>&1 </dev/null &
s=$!
for i in $(seq 1 17);do
 printf 'index=%s|power=%s|lux=' "$i" "$(cat "$power")"
 busctl --system --auto-start=no --timeout=1 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux || :
 sleep .32
done
c=0;wait "$q" || c=$?
b=0;wait "$s" || b=$?
cat raw
grep -E '^sensor\|Q(LightSensor|AmbientLightSensor|ProximitySensor)\|' qt || :
echo "ssc_rc=$b|qt_rc=$c|power=$(cat "$power")"
[ "$(ids)" = "$old" ]
echo sensor_services=unchanged
