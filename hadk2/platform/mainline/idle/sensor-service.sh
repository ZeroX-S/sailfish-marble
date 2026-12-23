#!/bin/sh
# Run as a single transaction. Use a runtime mask for recovery. This never
# changes the MCE, sensor HAL, radio, audio or desktop service processes.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022
mode=check
unit=sensorfwd.service
maskdir=/run/systemd/system/sensorfwd.service.d
drop=95-marble-als.conf
base=/usr/lib64/sensord-qt5/libalssensor-qt5.so
old=2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c
new=5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96
bb=/usr/libexec/marble-official/busybox
ctl(){ "$bb" timeout -k 1 8 systemctl "$@"; }
prop(){ ctl show "$unit" -p "$1" --value; }
als(){ busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor "$1"; }
clear(){
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] &&
 [ "$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_call_state)" = 'ss "none" "normal"' ] &&
 [ "$(als standbyOverride)" = 'b false' ]
}
others(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|android=$(lxc-info -n android -pH)"
 for n in mce dsme-server lipstick pulseaudio usb_moded;do
  p=$(pidof "$n") ||return 1
  echo "name=$n|pid=$p|ticks=$(awk '{print $22}' "/proc/$p/stat")"
 done
 for n in marble-halium-sensor-hal marble-halium-modem marble-ims-ipv6-policy marble-official-ims connman ofono;do
  p=$(ctl show "$n" -p MainPID --value) ||return 1
  [ "$p" -gt 1 ] && [ -s "/proc/$p/exe" ] ||return 1
  echo "name=$n|pid=$p|ticks=$(awk '{print $22}' "/proc/$p/stat")"
 done
}
safety(){
 [ "$(prop ActiveState)" = active ] && [ "$(prop NRestarts)" = 0 ] &&
 [ "$(prop FailureAction)" = none ] && [ "$(prop StartLimitAction)" = none ] &&
 [ -z "$(ctl show "$unit" -p RequiredBy -p BoundBy -p ConsistsOf -p OnFailure -p PropagatesStopTo --value|tr -d '\n')" ] &&
 [ "$(prop MainPID)" = "$previous" ] && clear
}
check(){
 p=$(prop MainPID) ||return 1
 [ "$p" -gt 1 ] && [ "$p" = "$(pidof sensorfwd)" ] && [ "$(prop ActiveState)" = active ] &&
 [ "$(als isValid)" = 'b true' ] &&
 [ "$(busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/proximitysensor local.ProximitySensor isValid)" = 'b true' ] &&
 [ -S /run/sensord.sock ] &&
 echo "$1  /proc/$p/root$base" |sha256sum -c - &&
 grep -q libhybrisalsadaptor-qt5.so "/proc/$p/maps" &&
 grep -q libhybrisproximityadaptor-qt5.so "/proc/$p/maps" &&
 echo "sensor=$p|ticks=$(awk '{print $22}' "/proc/$p/stat")|valid=als,proximity|restart_count=$(prop NRestarts)"
}
recover(){
 echo 'rollback=select-original'
 if [ ! -e "$maskdir" ];then mkdir -m 755 "$maskdir" ||return 1;fi
 [ -d "$maskdir" ] && [ ! -L "$maskdir" ] && ln -s /dev/null "$maskdir/$drop" ||return 1
 ctl daemon-reload ||return 1
 ctl reset-failed "$unit" ||:
 "$bb" timeout -k 2 50 systemctl restart "$unit" ||return 1
 sleep 2
 check "$old" ||return 1
 echo 'rollback=original|until=next-boot'
}
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(rpm -q --qf '%{SHA1HEADER}' adaptation-marble-sensorfw-als)" = c08d0993d69bea3d85b64832de58d224b5f50f08 ]
rpm -V --noscripts adaptation-marble-sensorfw-als
echo "$new  /usr/lib64/marble-als/libalssensor-qt5.so
$old  $base
dca82df074c688de4608924c4ce40ec0a6411296f1feab0f0f156f8f13fe40fe  /usr/lib/systemd/system/$unit.d/$drop" |sha256sum -c -
[ ! -e "$maskdir" ] && [ ! -L "$maskdir" ] ||exit 20
previous=$(pidof sensorfwd)
preserve=$(others)
echo "$preserve"
safety ||exit 21
if [ "$mode" = recover ];then check "$new" && recover;exit $?;fi
[ "$previous" = 7872 ]
check "$old"
[ "$mode" != check ] ||exit 0
[ "$mode" = activate ]
ctl daemon-reload
safety ||exit 22
[ "$(prop DropInPaths)" = "/usr/lib/systemd/system/$unit.d/90-marble-sensor-hal.conf /usr/lib/systemd/system/$unit.d/$drop" ]
[ "$preserve" = "$(others)" ]
clear
trap 'rc=$?; trap - EXIT HUP TERM INT; if ! recover;then echo "recovery=failed";exit 91;fi;exit "$rc"' EXIT
trap 'exit 61' HUP TERM INT
"$bb" timeout -k 2 50 systemctl restart "$unit"
sleep 3
check "$new" ||exit 32
[ "$p" != "$previous" ]
newpid=$p
sleep 2
check "$new" ||exit 33
[ "$newpid" = "$p" ] && [ "$(prop NRestarts)" = 0 ] ||exit 34
trap - EXIT HUP TERM INT
echo "activated=$unit|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(ctl --failed --no-legend|wc -l)"
[ "$preserve" = "$(others)" ]
echo 'preserved=11|boot=unchanged'
