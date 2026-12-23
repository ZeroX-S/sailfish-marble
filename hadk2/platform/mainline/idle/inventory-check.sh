#!/bin/sh
set -eu
ulimit -c 0
[ "$$" = 1 ] && [ ! -e /dev/hwbinder ] && [ ! -e /dev/binder ] && [ ! -e /run/sensord.sock ] && [ ! -e /run/dbus/system_bus_socket ] && [ -z "$(ls -A /sys)" ] && [ -z "$(ls -A /home)" ] ||exit 7
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
cd /run
cat >private.conf <<'BUS'
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="*"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
BUS
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
dbus-daemon --config-file=/run/private.conf --fork --nopidfile
expect='as 9 "accelerometersensor" "alssensor" "compasssensor" "gyroscopesensor" "magnetometersensor" "orientationsensor" "proximitysensor" "rotationsensor" "stepcountersensor"'
check_mode(){
 echo "test=$1"
 ssu-sysinfo -f |sort >"/run/flags-$1"
 echo "ssu=$(wc -l < "/run/flags-$1")|light=$(grep -cx Feature_LightSensor "/run/flags-$1" ||:)"
 capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'exec env -i PATH=/usr/bin:/bin HOME=/tmp LC_ALL=C QT_LOGGING_TO_CONSOLE=1 QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=minimal QT_IM_MODULE=compose QSG_RENDER_LOOP=basic XDG_RUNTIME_DIR=/run/user DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/no-system DBUS_SESSION_BUS_ADDRESS=unix:path=/run/no-session PULSE_SERVER=unix:/run/no-audio /run/qmlscene /run/control.qml' >ui.log 2>&1 &
 client=$!
 sleep .3
 if [ -e /proc/$client/maps ];then
  awk '$2~/x/ && $6~/libnemosystemsettings|libsystemsettings|libqminimal|qmlscene/ {print "map=" $6}' "/proc/$client/maps" |sort -u
 else echo 'no_qml_process=1';fi
 wait "$client" || { echo "qml_rc=$?";tail -10 ui.log;exit 45; }
 tail -20 ui.log
 capsh --drop=all --no-new-privs --shell=/bin/sh -- -c 'exec /usr/sbin/sensorfwd --config-file=/etc/sensorfw/primaryuse.conf --config-dir=/usr/share/marble-halium/sensors/sensorfw-config.d --no-context-info --no-magnetometer-bg-calibration --log-level=warning' >log 2>&1 &
 fw=$!
 sleep .45
 kill -0 "$fw" || { tail -10 log;exit 50; }
 call(){ busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager local.SensorManager "$@"; }
 list=$(call availableSensorPlugins)
 echo "found=$list"
 if [ "$1" = profile ];then
  [ "$list" = "$expect" ]
  for s in wakeup pressure humidity temperature lid tap;do
   [ "$(call loadPlugin s "${s}sensor")" = 'b false' ]
  done
  echo 'unavailable=6|wake_adapter_loaded=0'
  [ "$(grep -cE 'HYBRIS CTL|implicit|instantiation failed|adaptor .*can not be started' log ||:)" = 0 ]
  ! grep -q libhybriswakeupadaptor /proc/"$fw"/maps ||exit 35
  grep -Fq 'light=true|backlight=true|visible=true' ui.log
 else
  case "$list" in 'as 15 '*) ;; *) exit 23;;esac
  grep -Fq 'light=false|backlight=true|visible=false' ui.log
 fi
 kill -TERM "$fw"
 wait "$fw" ||:
 [ ! -e /run/sensord.sock ] ||rm -f /run/sensord.sock
}
if [ "$1" = trial ];then
 check_mode baseline
 cp profile/*.conf config/
 cp profile/*.ini csd/
 chmod 644 config/*.conf csd/*.ini
 check_mode profile
 { cat flags-baseline;echo Feature_LightSensor; }|sort > wanted
 cmp wanted flags-profile
 rm -f config/60-marble-sensors.conf csd/93-marble-light-hw-settings.ini
 check_mode restored
 cmp flags-restored flags-baseline
else
 check_mode "$1"
fi
echo "view=pass|mode=$1|system_bus=private|gpu=absent|hal=absent"
