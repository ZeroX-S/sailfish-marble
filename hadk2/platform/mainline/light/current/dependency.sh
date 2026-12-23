#!/bin/sh
# Passive review of the already running service graph. No DBus activation.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|mce=$(pidof mce)"
systemctl show mce.service -p BoundBy -p RequiredBy -p WantedBy -p RequisiteOf -p ConsistsOf -p PropagatesStopTo -p OnFailure -p UnitFileState -p RefuseManualStop -p RefuseManualStart -p KillMode -p Restart -p WatchdogUSec -p TimeoutStartUSec -p TimeoutStopUSec -p Type -p BusName -p NRestarts -p MainPID
for s in dsme.service droid-hal-init.service sensorfwd.service usb-moded.service sshd.socket connman.service ofono.service;do
 d=$(systemctl show "$s" -p ActiveState -p Requires -p BindsTo -p PartOf -p Requisite -p After -p Wants)
 echo "$d"|awk -F= -v n="$s" '$1=="ActiveState"{print "peer="n"|state="$2}$2~/(^| )mce.service( |$)/{print "peer="n"|dependency="$1}'
done
echo 'ed017cf696473348f484c9fb6e67fdbe26d6c3a33de575b3a5352c01328e604b  /usr/lib/systemd/system/mce.service.d/99-marble-light.conf
19c6a08aca4757ce259c811915a79c380e0ee4f8a9b74d78f95fa08ada4d4577  /usr/lib/systemd/system/mce.service.d/98-marble-display.conf
dd535bd3fad3bc118f1acc675eb4cb252f4eaa3cf36a489f33483860281b1100  /etc/systemd/system/mce.service.d/99-marble-dt2w-scale.conf
a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d  /usr/libexec/marble-als/mce
cf66b2a0dec88b72131f7ac84cf0fdc25af8aca3a402170bb2192b909591bcb8  /usr/lib64/marble-als/display.so
93ff94534aff3796ff49f7e8ae17c6c9836451e40df6bc9cada46880bee3678c  /usr/lib64/mce/modules/marble-mempsi.so'|sha256sum -c -
for item in get_display_status get_tklock_mode get_call_state get_inactivity_status get_memory_level;do
 echo "$item=$(busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$item")"
done
echo "lipstick=$(pidof lipstick)|dsme=$(pidof dsme-server)|sensorfwd=$(pidof sensorfwd)|pulse=$(pidof pulseaudio)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(systemctl --no-legend --failed|wc -l)"
