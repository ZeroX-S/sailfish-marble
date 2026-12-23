#!/bin/sh
# Same module list as the installed unit, unreachable hardware, private PID 1.
set -eu
ulimit -c 0
cd /run
[ "$$" = 1 ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ] ||exit 15
for path in /run/display /run/user/100000/dbus /dev/binder /dev/hwbinder /dev/snd /dev/input/event2 /dev/watchdog /sys/power /dev/fb0 /sys/class/power_supply /run/dbus/system_bus_socket /run/dsme/socket;do [ ! -e "$path" ] ||exit 16;done
[ "$(stat -f -c %T /sys)" = tmpfs ]
[ -z "$(ls -A /home)" ]
[ "$(stat -c %u:%g:%a /proc/pressure/memory)" = 1000:1000:664 ]
echo 'isolated=pid1|net=lo|input=absent|physical_display=absent|audio=absent|home=empty|binder=absent|power=absent'
cat >private.conf <<'BUS'
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="root"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
BUS
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
dbus-daemon --config-file=/run/private.conf --fork --nopidfile
[ -S /run/dbus/system_bus_socket ]
api(){
 busctl --address="$DBUS_SYSTEM_BUS_ADDRESS" --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$@"
}
summary(){
 grep -Ei 'failed to load|notifying systemd|brightness path|maximum brightness|terminating|settings failed|cannot init|critical|fatal|denied|want to quit|module .*not found|unloading|exit|sigterm|^.*warning:.*(init|module)' "/run/$tag.log"|cut -c1-151|tail -18 ||:
}
trap 'rc=$?; if [ "$rc" -ne 0 ];then tail -22 "/run/$tag.log" |cut -c1-180;fi;exit "$rc"' EXIT
for tag in original candidate repeat;do
 if [ "$tag" = original ];then
   testbin=/usr/libexec/marble-official/mce/mce
   count=23
 else
   testbin=/usr/libexec/marble-als/mce
   [ ! -f /run/provider.ini ] ||mv /run/provider.ini /etc/mce/93-marble-memory.ini
   count=24
 fi
 echo "start=$tag|image=$(sha256sum "$testbin"|cut -c1-64)"
 capsh --groups=1000 --drop=all --no-new-privs --shell=/bin/sh -- -c "exec $testbin --systemd --force-stderr -v -v" >"/run/$tag.log" 2>&1 &
 pid=$!
 sleep 1.1
 kill -0 "$pid"
 grep -Eq '^CapEff:[[:space:]]+0+$' "/proc/$pid/status"
 grep -Eq '^CapBnd:[[:space:]]+0+$' "/proc/$pid/status"
 [ "$(stat -Lc %d:%i /proc/$pid/exe)" = "$(stat -Lc %d:%i "$testbin")" ]
 echo "daemon=$pid|run=$tag|caps=0"
 awk '$6~/^\/usr\/lib64\/mce\/modules\/.*[.]so$/&&$2~/x/{print $6}' "/proc/$pid/maps" |sort -u >loaded
 echo "loaded=$(wc -l < loaded)|expected=$count"
 sed -n 's/^Modules=//p' /etc/mce/10mce.ini |tr ';' '\n'|sed '/^$/d' >want
 if [ "$count" = 24 ];then echo marble-mempsi >>want;fi
 sed 's@^@/usr/lib64/mce/modules/@;s@$@.so@' want|sort -u >expected
 if ! cmp expected loaded;then echo 'unmapped:';grep -vxFf loaded expected ||:;fi
 cat "/proc/$pid/status" |grep -E '^(Groups|NoNewPrivs|CapEff):'
 grep -i 'notifying systemd' "/run/$tag.log" ||:
 fds=0
 for fd in /proc/"$pid"/fd/[0-9]*;do
  [ "$(readlink "$fd"||:)" != /proc/pressure/memory ] ||fds=$((fds+1))
 done
 mem=$(api get_memory_level)
 echo "sample=$tag|memory=$mem|watchers=$fds|display=$(api get_display_status)|value=$(api get_config o /system/osso/dsm/display/display_brightness)"
 [ "$(api get_config o /system/osso/dsm/display/display_brightness)" = 'v i 95' ]
 grep -q 'notifying systemd' "/run/$tag.log"
 echo "tmpfs_backlight=$tag|brightness=$(cat /sys/class/backlight/ae94000.dsi.0/brightness)"
 sleep .6
 kill -0 "$pid"
 kill -TERM "$pid"
 rc=0;wait "$pid" ||rc=$?
 echo "stopped=$tag|status=$rc"
 summary
 [ "$rc" = 0 ]
 [ ! -e "/proc/$pid" ] && [ ! -e /run/mce.pid ]
 [ "$(busctl --address="$DBUS_SYSTEM_BUS_ADDRESS" --timeout=2 call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus NameHasOwner s com.nokia.mce)" = 'b false' ]
 [ "$count" = "$(wc -l < loaded)" ] && cmp expected loaded ||exit 21
 if [ "$tag" = original ];then
  [ "$mem" = 's "unknown"' ] && [ "$fds" = 0 ] ||exit 22
 else
  [ "$mem" = 's "normal"' ] && [ "$fds" = 2 ] ||exit 23
 fi
 sleep .25
done
echo 'all_modules=ready|shell=unaffected|mce_restarts_private=2|suspend_requested=0'
