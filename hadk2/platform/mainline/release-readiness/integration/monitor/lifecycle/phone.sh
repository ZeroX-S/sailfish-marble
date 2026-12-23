#!/bin/sh
# No live policy changes or system memory pressure. Limited child process lifetime.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
bb=/usr/libexec/marble-official/busybox
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ] && [ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 1500000 ]
echo "CHECK_ARCHIVE  $PROBE"|sha256sum -c -
sha256sum -c - <<'SUM'
93ff94534aff3796ff49f7e8ae17c6c9836451e40df6bc9cada46880bee3678c  /usr/lib64/mce/modules/marble-mempsi.so
53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225  /usr/lib64/dsme/marble-thermal.so
0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  /usr/libexec/marble-official/mce/mce
89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8  /usr/sbin/dsme-server
SUM
state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
 for app in lipstick pulseaudio mce dsme-server sensorfwd usb_moded;do echo "$app=$(pidof "$app")";done
 systemctl show marble-halium-camera -p MainPID -p NRestarts
 stat -c 'dbus=%d:%i' /run/dbus/system_bus_socket
 echo "memory=$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_memory_level)"
 for method in core_temperature battery_temperature estimate_surface_temperature;do
   echo "$method=$(busctl --system --auto-start=no --timeout=2 call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager "$method")"
 done
 echo "failures=$(systemctl --failed --no-legend|wc -l)"
 echo "psi_fs=$(stat -f -c %T /proc/pressure/memory)"
}
before=$(state)
echo "$before"
w=$(mktemp -d /run/marble-stage-mon.XXXXXXXX)
case "$w" in /run/marble-stage-mon.????????) ;;*)exit 12;;esac
echo "run=$(basename "$w")"
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 [ ! -e "$w/private/usr" ] || exit 84
 rm -rf -- "$w" ||rc=85
 after=$(state)
 echo "$after"
 [ "$before" = "$after" ] ||rc=86
 [ ! -e "$w" ] ||rc=87
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' HUP TERM INT
cd "$w"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
for sample in low pressure mixed;do
 "$bb" timeout -k 2 25 unshare --mount --propagation private --net --ipc --pid --fork --kill-child /bin/sh "$w/enter.sh" "$sample"
 [ "$before" = "$(state)" ] && [ ! -e "$w/private/usr" ] ||exit 44
done
echo 'monitor_test=completed|private=3|real_pressure=0|live_changes=0'
