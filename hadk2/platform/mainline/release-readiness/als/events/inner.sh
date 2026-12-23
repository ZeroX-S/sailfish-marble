#!/bin/sh
set -eu
cd /run
mode=$1
[ "$$" = 1 ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /dev/binder ] && [ ! -e /dev/hwbinder ] && [ ! -e /dev/uinput ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ ! -e /run/dbus/system_bus_socket ] && [ ! -e /run/sensord.sock ]
echo "isolation=$mode|host_bus=absent|net=lo|sysfs=0|hal=0|input=0"
trap 'rc=$?; if [ "$rc" != 0 ];then tail -18 /run/fw.log || :; tail -12 /run/qt.log || :;fi;exit "$rc"' EXIT
cat >private.conf <<'BUS'
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="*"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
BUS
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
dbus-daemon --config-file=/run/private.conf --fork --nopidfile
capsh --drop=all --no-new-privs --shell=/bin/sh -- -c 'exec /usr/sbin/sensorfwd --config-file=/etc/sensorfw/primaryuse.conf --config-dir=/etc/sensorfw/sensord.conf.d --no-context-info --no-magnetometer-bg-calibration --log-level=info' >/run/fw.log 2>&1 &
fw=$!
sleep 0.55
kill -0 "$fw"
[ -S /run/sensord.sock ]
grep -Eq '^CapEff:[[:space:]]+0+$' /proc/"$fw"/status
echo "daemon=$fw|channel=$(sha256sum /usr/lib64/sensord-qt5/libalssensor-qt5.so|cut -c1-64)"
sessions=1
if [ "$mode" = both ] || [ "$mode" = prior ];then sessions=2;fi
qt_plugin=/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so
echo "qt_plugin=$(sha256sum "$qt_plugin"|cut -c1-64)"
for i in $(seq 1 "$sessions");do
 echo "observe=$mode|round=$i"
 capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'exec env XDG_RUNTIME_DIR=/run/user/100000 QT_PLUGIN_PATH=/usr/lib64/qt5/plugins /run/light-reader 2400' >/run/qt.log 2>&1 &
 client=$!
 sleep 0.75
 kill -0 "$fw"; if ! kill -0 "$client" 2>/dev/null;then rc=0;wait "$client" ||rc=$?;echo "client_start_error=$rc|plugin_mode=$(stat -c %a "$qt_plugin")";exit 61;fi
 grep -Fq /libmarblealsadaptor-qt5.so /proc/"$fw"/maps
 grep -Fq /libalssensor-qt5.so /proc/"$fw"/maps
 if grep -Eq 'libhybrissensorfw|libhybrisalsadaptor' /proc/"$fw"/maps;then exit 62;fi
 grep -Eq '^Uid:[[:space:]]+100000[[:space:]]' /proc/"$client"/status
 inode=$(stat -Lc %i "$qt_plugin")
 awk -v i="$inode" '$5==i && $2~/x/ && $6~/libqtsensors_sensorfw.so$/{yes=1} END{exit !yes}' /proc/"$client"/maps
 echo "private_client_uid=100000|ssc_plugin=1|channel=1|binder_plugin=0"
 for n in 1 2 3;do
  reply=$(gdbus call --system --timeout 1 -d com.nokia.SensorService -o /SensorManager/alssensor -m local.ALSSensor.lux)
  echo "bus=$n|$reply"
  sleep .31
 done
 wait "$client" || exit 65
 cat /run/qt.log
 sleep .4
 kill -0 "$fw"
 snapshot=$(gdbus call --system --timeout 1 -d com.nokia.SensorService -o /SensorManager/alssensor -m local.ALSSensor.lux)
 echo "after_release=$mode|$snapshot"
 if [ "$mode" = both ];then
    grep -Fq 'light=1|ambient=1|ignored=0|active=0,0' /run/qt.log
    [ "$snapshot" = '((uint64 0, uint32 0),)' ] || exit 85
 fi
 echo "finished=$mode|round=$i"
done
kill -TERM "$fw"
wait "$fw" || :
echo "private_sensor_service=finished|mode=$mode"

