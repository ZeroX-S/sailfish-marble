#!/bin/sh
# Wait for a natural display-on interval only. No wake, application or
# brightness requests. A time-out is explicitly not a measurement.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
bl=/sys/class/backlight/ae94000.dsi.0
check(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|mce=$(pidof mce)|lipstick=$(pidof lipstick)|sensorfwd=$(pidof sensorfwd)|pulse=$(pidof pulseaudio)|hal=$(systemctl show marble-halium-sensor-hal -p MainPID --value)"
}
prior=$(check)
echo "$prior"
[ "$(cat /sys/class/remoteproc/remoteproc0/state)" = running ]
[ "$(cat /sys/class/remoteproc/remoteproc0/name)" = slpi ]
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
echo "PROBE_PIN  $PROBE"|sha256sum -c -
w=$(mktemp -d /run/marble-lux.XXXXXXXX)
finish(){
 rc=$?
 trap - HUP INT TERM EXIT
 cd /
 rm -rf -- "$w"
 [ "$prior" = "$(check)" ] && [ ! -e "$w" ] ||rc=71
 echo "cleanup=$rc|power=$(cat "$bl/bl_power")"
 exit "$rc"
}
trap finish EXIT
trap 'exit 90' HUP INT TERM
cd "$w"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
chmod 711 "$w" lib;chmod 755 light-fields lib/*
for i in $(seq 1 90);do
 read -r power < "$bl/bl_power"
 if [ "$power" = 0 ];then
  sleep .65
  if [ "$(cat "$bl/bl_power")" != 0 ];then continue;fi
  echo "panel=on|level=$(cat "$bl/brightness")|lux=$(busctl --system --timeout=2 --auto-start=no call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux)"
  "$bb" timeout -k 1 9 taskset -c 0 nice -n 19 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C LD_LIBRARY_PATH="$w/lib" "$w/light-fields" </dev/null
  echo "panel_end=$(cat "$bl/bl_power")|level=$(cat "$bl/brightness")|lux=$(busctl --system --timeout=2 --auto-start=no call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux)"
  exit 0
 fi
 sleep 1.25
done
echo 'panel=not-observed|measurement=none'
