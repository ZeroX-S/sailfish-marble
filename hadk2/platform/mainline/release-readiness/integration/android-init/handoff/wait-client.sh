# The caller returns immediately before registration. Observe the exact
# interface name requested by Android in the private manager's log.
[ ! -e "$r/dev/socket/property_service" ]
[ ! -e "$r/dev/kmsg" ] && [ ! -e "$r/dev/snd" ] && [ ! -e "$r/dev/input" ] ||exit 53
target=android.hardware.health@2.1::IHealth/default
echo "lookup_start=$(cut -d' ' -f1 /proc/uptime)"
early=0
(actor /system/bin/lshal debug "$target") >lab/first-request 2>lab/request-error ||early=$?
[ "$early" = 128 ] && [ ! -s lab/first-request ] ||exit 54
grep -Fxq "$target does not exist, or no permission to connect." lab/request-error
sleep .4
observed=$(sed -n 's/.*Unable to set property "ctl[.]interface_start" to "\([^"]*\)": connection failed.*/\1/p' lab/hsm)
[ "$observed" = "$target" ]
echo "probe_before=$early|absent=1|property_socket=absent|requested=$observed"
# This is a narrow dispatcher for a single test declaration. It never
# executes arbitrary commands from the file and never contacts Android init.
[ "$(awk '$1=="interface" {print $2"/"$3}' health-private.rc |grep -Fxc "$observed")" = 1 ]
[ "$(awk '$1=="service" {print $2" "$3}' health-private.rc)" = "health-hal-2-1 $svc" ]
[ "$(awk '$1=="user" {print $2}' health-private.rc)" = system ]
[ "$(awk '$1=="group" {print $2}' health-private.rc)" = system ]
grep -Fxq '    disabled' health-private.rc
grep -Fxq '    oneshot' health-private.rc
[ "$(wc -l < health-private.rc)" = 9 ]
echo "manual_dispatch=1|source=health-private.rc|class_start=0|init=0"
