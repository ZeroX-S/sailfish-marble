#!/bin/sh
set -eu
mode=$1
echo "channel=$mode"
trap 'rc=$?;if [ "$rc" -ne 0 ];then tail -26 /run/fw.log;tail -12 /run/qt.log;fi;exit "$rc"' EXIT
echo 818dcdba407549bc9ded6e6288eabd94 >/etc/machine-id
if ! grep -q '^defaultuser:' /etc/passwd;then
 echo 'defaultuser:x:100000:100000:fixture:/tmp:/bin/sh' >> /etc/passwd
 echo 'defaultuser:x:100000:' >> /etc/group
fi
cat >/run/private.conf <<'BUS'
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="*"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
BUS
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
dbus-daemon --config-file=/run/private.conf --fork --nopidfile
cat >/etc/sensorfw/primaryuse.conf <<'SETTINGS'
[plugins]
alsadaptor=alsadaptor-sysfs
[als]
path=/run/lux
seek=1
dataranges="0=>50000"
intervals="50=>200"
default_interval=75
SETTINGS
printf '[available]\nalssensor=True\n' >/etc/sensorfw/sensord.conf.d/99-als-test.conf
[ "$mode" = no-source ] || echo 0 > /run/lux
/usr/sbin/sensorfwd -c=/etc/sensorfw/primaryuse.conf --log-level=info --no-magnetometer-bg-calibration >/run/fw.log 2>&1 &
pid=$!
sleep .5
kill -0 "$pid"
runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 /run/qt-sensors > /run/qt.log 2>&1 &
client=$!
get(){
 echo "stage=$1|$(gdbus call --system --timeout 1 -d com.nokia.SensorService -o /SensorManager/alssensor -m local.ALSSensor.lux || echo unavailable)"
}
sleep 1
get initial
if [ "$mode" = dark ] || [ "$mode" = dark-stock ];then
 sleep 1;get still_dark
elif [ "$mode" != no-source ];then
 for v in 0 75 75 480 0;do echo "$v" >/run/lux;sleep .65;get "$v";done
fi
wait "$client"
kill -0 "$pid"
grep -E '^sensor\|Q(AmbientLightSensor|LightSensor)' /run/qt.log
grep -iE 'alsadaptor|ALSSensorChannel|lux' /run/fw.log|tail -16
kill -TERM "$pid";wait "$pid"||:
