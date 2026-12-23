#!/bin/sh
set -eu
mode=$1
cd /run
trap 'rc=$?; if [ "$rc" != 0 ];then tail -28 /run/*.log;fi;exit "$rc"' EXIT
cat > /run/private.conf <<'END'
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="root"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
END
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
echo 818dcdba407549bc9ded6e6288eabd94 >/etc/machine-id
dbus-daemon --config-file=/run/private.conf --fork --nopidfile
cap(){ printf 'MemTotal:       11241232 kB\nMemAvailable:   %s kB\n' "$1" > /run/fixture/meminfo; }
cap 9022204
if [ "$mode" = memory ];then cap 650000;fi
printf 'some avg10=0.00 avg60=0.00 avg300=0.00 total=0\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0\n' > /run/fixture/pressure/memory
b=/sys/class/power_supply/qcom-battmgr-bat
if [ "$mode" != late ];then echo 235 > "$b/temp";fi
if [ "$mode" = corrupt ];then echo broken > "$b/temp";fi
zone(){ f=/sys/class/thermal/thermal_zone$1; mkdir -p "$f";echo "$2" > "$f/type";echo "$3" > "$f/temp"; }
zone 1 gpu-top-thermal 80000
zone 17 pm8350-thermal 70000
if [ "$mode" != no-cpu ];then
 zone 25 cpu0-thermal 28100
 zone 9 cpu7-top-thermal 31400
 zone 2 cpu3-thermal 29800
 zone 16 cpu1-thermal 30300
 zone 13 cpu2-thermal 29500
 zone 31 cpu4-top-thermal 27800
 zone 87 cpu4-bottom-thermal 28000
 zone 8 cpu5-top-thermal 30100
 zone 12 cpu5-bottom-thermal 29100
 zone 4 cpu6-top-thermal 28600
 zone 39 cpu6-bottom-thermal 30000
 zone 63 cpu7-middle-thermal 29000
 zone 24 cpu7-bottom-thermal 28000
fi
if [ "$mode" = duplicate ];then zone 23 cpu3-thermal 113900;fi
if [ "$mode" = memory ] || [ "$mode" = base ] || [ "$mode" = integrated ] || [ "$mode" = missing ];then
 # The original module list is checked on the host. Keep hardware plugins
 # out of this headless test unless specifically exercising the entire list.
 if [ "$mode" != integrated ] && [ "$mode" != missing ];then
   extra=""; [ "$mode" = base ] || extra='marble-mempsi;'
   printf '[Modules]\nModules=memnotify;mempressure;%s\n' "$extra" > /etc/mce/99-test.ini
 fi
 /run/mce-bin --force-stderr -v > /run/mce.log 2>&1 &
 mcepid=$!
fi
if [ "$mode" != memory ];then
 path=/usr/lib64/dsme
 set -- -p "$path/dbusproxy.so" -p "$path/thermalmanager.so" -p "$path/thermalsensor_generic.so"
 set -- "$@" -p "$path/dbusautoconnector.so"
 if [ "$mode" != base ];then
    # Exercise production startup.so, retaining the order from the candidate.
    # Omit unrelated hardware, watchdog, power policy and shutdown components.
    grep -E '^(dbusproxy|thermalmanager|thermalsensor_generic|marble-thermal|dbusautoconnector)\.so$' /run/all-modules > /etc/dsme/modules.conf
    [ "$(wc -l < /etc/dsme/modules.conf)" = 5 ]
    set -- -p "$path/startup.so"
 fi
 dsme-server -l stderr -v debug "$@" > /run/dsme.log 2>&1 &
 dsmepid=$!
fi
memory(){ gdbus call --system --timeout 2 -d com.nokia.mce -o /com/nokia/mce/request -m com.nokia.mce.request.get_memory_level; }
thermal(){ gdbus call --system --timeout 2 -d com.nokia.thermalmanager -o /com/nokia/thermalmanager -m "com.nokia.thermalmanager.$1"; }
sleep 2
if [ -n "${mcepid:-}" ];then
 kill -0 "$mcepid"
 echo "mce_initial=$(memory)"
fi
if [ -n "${dsmepid:-}" ];then
 kill -0 "$dsmepid"
 for m in battery_temperature core_temperature estimate_surface_temperature get_thermal_state; do
   echo "dsme=$m|$(thermal "$m")"
 done
fi
expect(){
 what=$1
 i=0
 while [ "$i" -lt "$2" ];do
  got=$(memory)
  if [ "$got" = "('$what',)" ];then echo "mce_level=$what|poll=$i";return 0;fi
  sleep 1;i=$((i+1))
 done
 echo "MCE expected=$what got=$got"
 exit 1
}
case "$mode" in
 base|missing) expect unknown 2;;
 integrated) expect normal 2;grep -F '/marble-mempsi.so' "/proc/$mcepid/maps"|head -1;;
 memory)
  expect warning 2
  cap 250000
  expect critical 9
  cap 1000000
  expect warning 5
  cap broken
  expect unknown 5
  cap 9022204
  expect normal 5
  grep -qF '/marble-mempsi.so' "/proc/$mcepid/maps"
  ;;
esac
if [ -n "${dsmepid:-}" ];then
 [ "$(thermal estimate_surface_temperature)" = '(-9999,)' ]
 [ "$(thermal get_thermal_state)" = "('normal',)" ]
 case "$mode" in
 base|no-cpu|duplicate|missing) [ "$(thermal core_temperature)" = '(-9999,)' ];;
 *) [ "$(thermal core_temperature)" = '(31,)' ];;
 esac
 case "$mode" in
 late)
   [ "$(thermal battery_temperature)" = '(-9999,)' ]
   echo 235 > "$b/temp"
   sleep 3
   echo "dsme_delayed_battery=$(thermal battery_temperature)"
   [ "$(thermal battery_temperature)" = '(24,)' ];;
 corrupt|base|missing) [ "$(thermal battery_temperature)" = '(-9999,)' ];;
 *) [ "$(thermal battery_temperature)" = '(24,)' ];;
 esac
 echo "dsme_assertions=pass|mode=$mode"
fi
if [ "$mode" = shutdown ];then
 kill -TERM "$dsmepid"
 wait "$dsmepid" || { echo "exit=$?";exit 1; }
 echo clean_exit=pass
fi
