#!/bin/sh
# Start one short-lived, unprivileged Sailfish Qt client. Keep all peer data
# inside BlueZ/Qt and publish only counts and lifecycle transitions.
set -eu
umask 077
ulimit -c 0
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
mode=KIND_SELECTED
case "$mode" in inspect|discovery|release) ;;*)exit 2;;esac
bb=/usr/libexec/marble-official/busybox
b=$(cat /proc/sys/kernel/random/boot_id)
[ "$b" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(id -u defaultuser)" = 100000 ] && [ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(rpm -q --qf '%{SHA1HEADER}' adaptation-marble-halium-bluetooth)" = 41cc5e6701c2260f89d6c6b9e0971b45a503f920 ]
[ "$(rpm -q --qf '%{SHA1HEADER}' bluez5)" = 2aef5b56e7a07aac1c4be03f51d65068f18776b0 ]
[ "$(rpm -q --qf '%{SHA1HEADER}' connman)" = 12b26a73bdf7cb5cfeda972fde25201292f0bbe3 ]
rpm -V --noscripts adaptation-marble-halium-bluetooth kf5bluezqt-bluez5-declarative connman-qt5-declarative
echo "TAR_HASH  $PROBE"|sha256sum -c -
sha256sum -c - <<'PINS'
7f61384712e550856faa354770ef35d90766fc14b79d09c1275f0ea91dbb7eba  /usr/share/jolla-settings/pages/bluetooth/bluetoothSettings.qml
af20986c7f312261d70107459690b3c8307c7d175c31606cea2587aa60a712fa  /usr/lib64/qt5/qml/org/kde/bluezqt/DevicesModel.qml
a53cfc7d4b78b5b3fc006688a32e5ff3a258403388d4a89b4d652051713c7db8  /usr/lib64/qt5/qml/Sailfish/Bluetooth/BluetoothNearbyDevices.qml
66d33a8e1cd12790c5e3c1051746e6b866690ca9bfe2388585ca75d6fcc16e81  /usr/lib64/qt5/qml/org/kde/bluezqt/libbluezqtextensionplugin.so
0381c7ce23e0ae3fbe23f3da2dfd9baf95ffbe00bfcc5ca1789bbf9fd86169b7  /usr/lib64/libKF5BluezQt.so.5.112.0
PINS
rf=/sys/class/rfkill/rfkill1
panel=/sys/class/backlight/ae94000.dsi.0/bl_power
[ "$(readlink -f "$rf")" = /sys/devices/virtual/bluetooth/hci0/rfkill1 ]
db(){ busctl --system --auto-start=no --no-pager --timeout=2 "$@"; }
mce(){ db call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$1"; }
bz(){ db get-property org.bluez /org/bluez/hci0 org.bluez.Adapter1 "$1"; }
tech(){ db call net.connman /net/connman/technology/bluetooth net.connman.Technology GetProperties; }
ready(){
 [ "$(cat "$panel")" = 4 ] && [ "$(mce get_tklock_mode)" = 's "locked"' ] &&
 [ "$(mce get_call_state)" = 'ss "none" "normal"' ] && [ "$(mce get_inactivity_status)" = 'b true' ] &&
 [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ] &&
 [ "$(cat /sys/class/net/wlan0/carrier)" = 1 ] && [ "$(cat "$rf/hard")" = 0 ]
}
state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|container=$(lxc-info -n android -pH)"
 for proc in bluetoothd bluebinder lipstick pulseaudio sensorfwd mce dsme-server;do
  pid=$(pidof "$proc") ||return 5
  echo "owner=$proc|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
 done
 for unit in connman bluetooth marble-halium-bluebinder marble-halium-bluetooth-device;do
  dbus=$(systemctl show "$unit.service" -p ActiveState -p MainPID -p NRestarts -p Result)
  echo "$dbus"|grep -Fxq ActiveState=active && echo "$dbus"|grep -Fxq NRestarts=0 ||return 7
  echo "unit=$unit|pid=$(echo "$dbus"|sed -n 's/^MainPID=//p')"
 done
 echo "wifi=$(cat /sys/class/net/wlan0/carrier)|radio=$(cat /sys/class/rfkill/rfkill0/soft)|failed=$(systemctl --failed --no-legend|wc -l)"
}
# Never send peer properties through SSH. Count only Device1 objects on hci0
# and indications of protected or connected state. Transient RSSI is a count.
objects(){
 raw=$(db call org.bluez / org.freedesktop.DBus.ObjectManager GetManagedObjects) ||return 1
 printf '%s\n' "$raw" |awk '{
   for(i=1;i<=NF;i++) {
     if($i=="\"org.bluez.Adapter1\"")a++
     if($i=="\"org.bluez.Device1\"")n++
     if($i=="\"RSSI\"" && $(i+1)=="n")r++
     if($i=="\"org.bluez.NetworkServer1\"")b++
     if($i~/^"(Paired|Bonded|Trusted|Connected)"$/ && $(i+1)=="b" && $(i+2)=="true")p++
   }
 }END{if(a!=1)exit 1;print n+0,r+0,p+0,b+0}'
}
clear_bus(){
 [ "$(bz Discoverable)" = 'b false' ] && [ "$(bz Pairable)" = 'b false' ] &&
 [ "$(bz Discovering)" = 'b false' ] && tech |grep -Fq '"Connected" b false' &&
 tech | grep -Fq '"Tethering" b false'
}
off(){
 [ "$(bz Powered)" = 'b false' ] && [ "$(cat "$rf/soft")" = 1 ] &&
 tech|grep -Fq '"Powered" b false' && clear_bus
}
ready && off ||exit 11
db call net.connman / net.connman.Manager GetProperties |grep -Fq '"OfflineMode" b false'
[ "$(objects)" = '0 0 0 1' ] ||exit 12
previous=$(state)
echo "$previous"
echo "start=$mode|powered=0|soft=1|hard=0|visible=0|pairable=0|connected=0|devices=0"
for f in /run/mbl-bt.*;do [ ! -e "$f" ] && [ ! -L "$f" ] ||exit 13;done
w=$(mktemp -d /run/mbl-bt.XXXXXXXX)
case "$w" in /run/mbl-bt.????????) ;;*)exit 14;;esac
cd "$w"
child=
unclaimed(){
 [ "$(bz Discovering)" = 'b false' ] && tech|grep -Fq '"Connected" b false' &&
 tech|grep -Fq '"Tethering" b false'
}
nonpairable(){
 [ "$(bz Pairable)" != 'b false' ] ||return 0
 [ "$mode" != inspect ] && grep -q '^qml: bt_test=enable|' ui.log &&
 [ "$(cat /proc/sys/kernel/random/boot_id)" = "$b" ] && [ "$(pidof bluetoothd)" = 4698 ] &&
 [ "$(bz Discoverable)" = 'b false' ] && unclaimed ||return 1
 "$bb" timeout -k 1 5 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C busctl --system --no-pager --auto-start=no --timeout=3 set-property org.bluez /org/bluez/hci0 org.bluez.Adapter1 Pairable b false ||return 1
 [ "$(bz Pairable)" = 'b false' ] ||return 1
 echo "pairable_reverted=1|during=$1"
}
restore(){
 if off;then return 0;fi
 [ "$mode" != inspect ] && grep -q '^qml: bt_test=enable|' ui.log && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$b" ] ||return 1
 # In case of client exit, wait for BlueZ to drop only its own lease.
 for t in 1 2 3 4 5 6;do
  if unclaimed;then break;fi
  sleep .25
 done
 unclaimed ||return 1
 ob=$(objects) ||return 1
 set -- $ob
 [ "$#" = 4 ] && [ "$3" = 0 ] && [ "$4" = 1 ] ||return 1
 if [ "$(bz Powered)" = 'b true' ] || tech|grep -Fq '"Powered" b true';then
  echo "releasing=connman|other_sessions=0|peers_in_use=0"
  "$bb" timeout -k 1 6 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C busctl --system --no-pager --timeout=4 --auto-start=no call net.connman /net/connman/technology/bluetooth net.connman.Technology SetProperty sv Powered b false >/dev/null 2>&1 ||:
 fi
 for n in 1 2 3 4 5 6 7;do
  sleep .33
  if [ "$(bz Powered)" = 'b false' ] && [ "$(cat "$rf/soft")" = 1 ];then
   nonpairable cleanup || return 1
   if off;then return 0;fi
  fi
 done
 return 1
}
cleanup(){
 rc=$?
 trap - EXIT HUP INT TERM
 if [ -n "$child" ];then wait "$child" ||:;fi
 restore ||rc=61
 after=$(state) ||rc=62
 [ "$after" = "$previous" ] ||rc=63
 ob=$(objects)||{ ob='0 0 1 0';rc=64; }
 set -- $ob
 [ "$3" = 0 ] ||rc=65
 echo "safety=final|pairable=$(bz Pairable)|visible=$(bz Discoverable)|hard=$(cat "$rf/hard")"
 echo "restored=$rc|soft=$(cat "$rf/soft")|powered=$(bz Powered)|discovering=$(bz Discovering)|device_objects=$1|in_use=$3"
 cd /
 rm -rf -- "$w"||rc=66
 [ ! -e "$w" ] && [ "$(cat "$panel")" = 4 ] ||rc=67
 echo "$after"
 echo "cleanup=$rc|end=$(cat /proc/sys/kernel/random/boot_id)|screen=$(cat "$panel")"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 71' HUP TERM INT
tar -xf "$PROBE"
sha256sum -c - <<'CLIENT'
870b160a858bb0b7492ee5a65af999cd135197e7a099c1d981ee321265ba3112  qmlscene
QML_HASH  Discovery.qml
CLIENT
chmod 711 "$w";chmod 755 qmlscene;chmod 644 Discovery.qml
mkdir -m700 home;chown defaultuser home
echo "run=${w##*/}|uid=100000|package=TAR_HASH"
"$bb" timeout -k 2 24 taskset -c 0 nice -n 19 runuser -u defaultuser -- env -i HOME="$w/home" XDG_RUNTIME_DIR="$w/home" PATH=/usr/bin:/bin LC_ALL=C QT_LOGGING_TO_CONSOLE=1 QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=minimal QT_IM_MODULE=compose QSG_RENDER_LOOP=basic QML_DISABLE_DISK_CACHE=1 DBUS_SESSION_BUS_ADDRESS=unix:path="$w/home/no-session" PULSE_SERVER=unix:"$w/home/no-pulse" "$w/qmlscene" "$w/Discovery.qml" </dev/null >ui.log 2>&1 &
child=$!
sleep .64
p=
for q in $(pidof qmlscene ||:);do
 [ "$(readlink "/proc/$q/exe" 2>/dev/null||:)" = "$w/qmlscene" ] ||continue
 [ -z "$p" ] ||exit 24
 p=$q
done
if [ -n "$p" ];then
 grep -Eq '^Uid:[[:space:]]+100000[[:space:]]' /proc/"$p"/status ||exit 25
 echo "qt=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
 awk '$2~/x/ && $6~/libbluezqtextensionplugin.so|libConnmanQtDeclarative.so|libqminimal.so|libKF5BluezQt|libconnman-qt/ {print "module=" $6}' /proc/"$p"/maps |sort -u
fi
# Independent checks from the host D-Bus. Only the Qt process starts or stops
# discovery. Address and display-name fields are never written to the log.
if [ "$mode" != inspect ] && [ -n "$p" ];then
 seen=0
 for tick in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20;do
  sleep .52
  [ -d "/proc/$p" ] ||break
  on=$(bz Powered) ||exit 32
  scanning=$(bz Discovering) ||exit 32
  visible=$(bz Discoverable) ||exit 32
  enable=$(bz Pairable) ||exit 32
  cnt=$(objects) ||exit 32
  set -- $cnt
  [ "$#" = 4 ] ||exit 32
  wireless=$(cat /sys/class/net/wlan0/carrier)
  soft=$(cat "$rf/soft")
  hard=$(cat "$rf/hard")
  bm=$(tech) ||exit 32
  power=error
  if echo "$bm"|grep -Fq '"Powered" b true';then power=on;fi
  if echo "$bm"|grep -Fq '"Powered" b false';then power=off;fi
  echo "watch=$tick|t=$(cut -d' ' -f1 /proc/uptime)|pid=$p|connman=$power|powered=$on|discovering=$scanning|visible=$visible|pairable=$enable|soft=$soft|hard=$hard|devices=$1|rssi=$2|protected=$3|network=$4|wifi=$wireless"
  if [ "$visible" != 'b false' ] || [ "$3" != 0 ] || [ "$wireless" != 1 ] || [ "$hard" != 0 ];then exit 36;fi
  if [ "$enable" = 'b true' ] && [ "$on" = 'b true' ] && [ "$scanning" = 'b false' ];then
   nonpairable startup ||exit 40
  fi
  if [ "$on" = 'b true' ] && [ "$power" = on ] && [ "$scanning" = 'b true' ] && [ "$soft" = 0 ] && [ "$1" -gt 0 ] && [ "$2" -gt 0 ];then
   seen=$((seen+1))
  fi
 done
 echo "qualified=$seen"
fi
rc=0;wait "$child"||rc=$?;child=
grep -E '^qml: bt_test=[a-z_]+[|]tick=[0-9]+([|][a-z]+=[0-9]+)+$' ui.log||:
if [ "$mode" = inspect ] && off;then
 grep -E '^file:[/]+run/mbl-bt[.][a-zA-Z0-9]+/Discovery.qml:[0-9]+(:[0-9]+)?:? ' ui.log |head -9|cut -c1-193 ||:
fi
awk '/is not (installed|a type)|Cannot assign|TypeError|ReferenceError|Cannot load|is not a function|Invalid property|is not available|Cannot read property|Expected token|is not ready/ {bad++}END{print "qml_errors="bad+0;exit(bad!=0)}' ui.log || exit 29
echo "scene_exit=$rc"
[ "$rc" = 0 ] && [ -n "$p" ] && [ ! -e "/proc/$p" ] ||exit 26
case "$mode" in
 inspect) grep -q '^qml: bt_test=idle|' ui.log;;
 discovery) grep -q '^qml: bt_test=complete|' ui.log && [ "$seen" -ge 3 ] ||exit 37;;
 release)
  grep -q '^qml: bt_test=leaving|' ui.log && [ "$seen" -ge 3 ] ||exit 38
  for n in 1 2 3 4 5 6;do sleep .3;[ "$(bz Discovering)" != 'b false' ] ||break;done
  echo "client_left=1|powered=$(bz Powered)|discovering=$(bz Discovering)"
  [ "$(bz Discovering)" = 'b false' ] && [ "$(bz Powered)" = 'b true' ] ||exit 39;;
esac
