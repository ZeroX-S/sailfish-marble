#!/bin/sh
# Only run after starting the private sensor daemon.
set -eu
[ "$$" = 1 ] && [ "$(stat -f -c %T /sys)" = tmpfs ]
[ "$(stat -f -c %T /run)" = tmpfs ] && [ ! -e /sys/class ] && [ ! -e /dev/snd ] && [ ! -e /dev/fb0 ]
[ ! -e /dev/watchdog ] && [ ! -e /sys/power ] && [ ! -e /dev/input/event2 ]
[ "$DBUS_SYSTEM_BUS_ADDRESS" = unix:path=/run/dbus/system_bus_socket ]
[ -S /run/dbus/system_bus_socket ] && [ -S /run/sensord.sock ]
[ "$(pidof sensorfwd)" = "$fw" ]
echo "private_light=$mode|power=absent|display=absent|bus=isolated"
echo "$mode" >/run/marble-only-light-test
sha256sum /usr/libexec/marble-official/mce/mce /usr/lib64/mce/modules/filter-brightness-als.so /usr/lib64/mce/modules/marble-light-check.so /etc/mce/20als-defaults.ini
capsh --drop=all --no-new-privs --shell=/bin/sh -- -c 'exec /usr/libexec/marble-official/mce/mce --force-stderr -v -v' >/run/mce.log 2>&1 &
mce=$!
sleep 2
if ! kill -0 "$mce" 2>/dev/null;then tail -20 /run/mce.log;exit 32;fi
grep -Eq '^CapEff:[[:space:]]+0+$' /proc/"$mce"/status
awk '$6~/mce\/modules\/.*[.]so/ && $2~/x/ {print "module=" $6}' /proc/"$mce"/maps |sort -u >/run/loaded
cat /run/loaded
[ "$(wc -l < /run/loaded)" = 2 ] ||exit 33
for n in 1 2 3 4 5 6 7 8 9;do
 echo "lux=$n|$(gdbus call --system --timeout 1 -d com.nokia.SensorService -o /SensorManager/alssensor -m local.ALSSensor.lux || echo unavailable)"
 sleep .75
done
sleep 0.75
kill -0 "$mce";kill -0 "$fw"
kill -TERM "$mce";wait "$mce" || :
grep -E 'als_observe=|ALS: (UPDATE|NOTIFY)|alssensor.*(error|fail)|als.*(start|enabled=)' /run/mce.log|head -86||:
if ! grep -q 'als_observe=36' /run/mce.log;then tail -18 /run/mce.log;exit 34;fi
echo "isolated_mce=complete|display_hardware=0"
