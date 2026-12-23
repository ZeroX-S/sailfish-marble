#!/bin/sh
# Only check a running release. Never start or restart a daemon or power up hardware.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
fail(){
 echo "observer_active=no|reason=$1"
 exit 2
}
[ "$(id -u)" = 0 ] ||fail insufficient-inspection-access
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble ||fail wrong-board
grep -Fxq ID=sailfishos /etc/sailfish-release && grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release ||fail wrong-os
b=$(cat /proc/sys/kernel/random/boot_id)
k=$(uname -r)
bb=/usr/libexec/marble-official/busybox
name=adaptation-marble-dsme-temperature
package=$(rpm -q --qf '%{NEVRA}|%{SHA1HEADER}' "$name")
echo "boot=$b|kernel=$k|observer=$package"
case "$k|$package" in
 "7.2.8|$name-0.1-1.current2.aarch64|69853de64eb4718c820424c11c37cc44e3dbd58d")
    config=18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691
    iphb=iphb.so
    timer=e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748;;
 "7.2.8-marble-hadk2|$name-0.1-1.hadk2.8.aarch64|5040bcc38bedcb43051a0578e2409c936abe5562")
    config=ef8336dc3d0bffe5d5bfbd775ae61f2a4ad3c480493380da7d80c28158faa9ac
    iphb=marble-iphb.so
    timer=711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f;;
 *)fail kernel-or-rpm-mismatch;;
esac
[ "$b" != 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ] && [ -n "${PREVIOUS_BOOT:-}" ] && [ "$b" != "$PREVIOUS_BOOT" ] ||fail new-boot-not-proven
[ "$(printf '%s\n' "$PREVIOUS_BOOT"|grep -Ec '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')" = 1 ] ||fail old-id-format
rpm -V --noscripts dsme "$name" ||fail installed-change
echo "$config  /etc/dsme/modules.conf" |sha256sum -c -
pid=$(pidof dsme-server)
start=$(awk '{print $22}' /proc/"$pid"/stat)
systemctl is-active --quiet dsme ||fail dsme-inactive
[ "$(readlink /proc/"$pid"/exe)" = /usr/sbin/dsme-server ] ||fail process
mapped(){
 path=/usr/lib64/dsme/$1
 echo "$2  $path" |sha256sum -c -
 [ "$(stat -Lc %d:%i "$path")" = "$(stat -Lc %d:%i /proc/"$pid"/root"$path")" ] ||fail different-view
 ino=$(stat -Lc %i "$path")
 awk -v i="$ino" -v p="$path" '$5==i && $6==p && $2~/x/ && NF==6 {n++} END{exit !(n==1)}' /proc/"$pid"/maps ||fail missing-mapping
}
mapped marble-thermal.so 7c383b5c841016c065de7a3e45784153f68f7905ebd15e4ef277e74a39049919
mapped "$iphb" "$timer"
[ "$(awk '$6~/\/(marble-)?iphb[.]so$/ && $2~/x/{n++}END{print n+0}' /proc/"$pid"/maps)" = 1 ] ||fail ambiguous-iphb
owner(){
 "$bb" timeout -k 1 4 busctl --system --timeout=2 --auto-start=no call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetConnectionUnixProcessID s com.nokia.thermalmanager
}
query(){
 "$bb" timeout -k 1 4 busctl --system --timeout=2 --auto-start=no call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager "$1"
}
[ "$(owner)" = "u $pid" ] ||fail wrong-owner
for f in battery_temperature core_temperature estimate_surface_temperature;do
 result=$(query "$f") ||fail unavailable
 echo "read=$f|$result"
 case "$f" in
  estimate_surface_temperature) [ "$result" = "i -9999" ] ||fail unexpected-surface-provider;;
  *) printf '%s\n' "$result" |awk '$1=="i" && NF==2 && $2~/^-?[0-9]+$/ && $2>=-50 && $2<=200 {ok++} END{exit !(ok==1)}' ||fail unreadable;;
 esac
done
[ "$(owner)" = "u $pid" ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$b" ] &&
[ "$(pidof dsme-server)" = "$pid" ] && [ "$(awk '{print $22}' /proc/"$pid"/stat)" = "$start" ] ||fail changed-session
echo "observer_active=yes|pid=$pid|start=$start|scope=identity-and-availability|calibration=untested|surface=missing"
