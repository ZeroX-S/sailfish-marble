#!/bin/sh
# Run a single ALS-only client in its own SensorFW session, as defaultuser.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = '0:7.2.8' ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(id -u defaultuser)" = 100000 ]
bb=/usr/libexec/marble-official/busybox
p=$(pidof sensorfwd)
[ "$p" = 7872 ]
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 3000000 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
echo "6e62fd6aa2874cc7661dbb74c7f1845fa7ecdefacf41b75978c2590dd0478db8  $PROBE" |sha256sum -c -
request(){
 busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor "$1"
}
identities(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
 for process in sensorfwd mce dsme-server lipstick pulseaudio usb_moded;do
  pid=$(pidof "$process") ||return 1
  echo "$process=$pid|start=$(awk '{print $22}' "/proc/$pid/stat")"
 done
 echo "display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 echo "bus=$(stat -c %i /run/dbus/system_bus_socket)|socket=$(stat -c %i /run/sensord.sock)"
 echo "override=$(request standbyOverride)"
 echo "failed=$(systemctl --no-legend --failed|wc -l)"
 systemctl show marble-halium-sensor-hal -p MainPID -p NRestarts -p ActiveState
}
[ "$(request isValid)" = 'b true' ]
[ "$(request standbyOverride)" = 'b false' ]
before=$(identities)
echo "$before"
w=$(mktemp -d /run/marble-als-session.XXXXXXXX)
case "$w" in /run/marble-als-session.????????) ;; *)exit 41;;esac
echo "run=$(basename "$w")"
cleanup_trace(){ :; }
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cleanup_trace ||rc=71
 rm -rf -- "$w" ||rc=72
 [ ! -e "$w" ] ||rc=73
 after=$(identities) ||rc=74
 echo "$after"
 [ "$before" = "$after" ] ||rc=75
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 60' HUP INT TERM
install -m 755 "$PROBE" "$w/client"
chmod 711 "$w"
run_client(){
 echo "phase=$1|uptime=$(cut -d' ' -f1 /proc/uptime)"
 "$bb" timeout -k 3 15 taskset -c 0 nice -n 19 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C XDG_RUNTIME_DIR=/run/user/100000 "$w/client" "$1" </dev/null
 sleep .23
 echo "finished=$1|override=$(request standbyOverride)|cache=$(request lux)"
 [ "$(request standbyOverride)" = 'b false' ] && [ "$(pidof sensorfwd)" = "$p" ] ||exit 65
}
# Single-client baseline, no diagnostic instrumentation.
run_client normal
