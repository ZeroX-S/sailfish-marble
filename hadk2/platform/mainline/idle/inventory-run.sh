#!/bin/sh
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
mode=INVENTORY_MODE
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
bb=/usr/libexec/marble-official/busybox
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
pkg=adaptation-marble-sensor-inventory
rel=$pkg-0.1-1.aarch64
header=1be8125f656072e49037e80bc891b90269cf0505
cfg=/usr/share/marble-halium/sensors/sensorfw-config.d/60-marble-sensors.conf
ini=/usr/share/csd/settings.d/93-marble-light-hw-settings.ini
old=ee6e65ef832fc74b350a04f0b3677b90b971a9984cb46fa4d26220cf7afaf82b
view(){
 "$bb" timeout -k 1 18 taskset -c 0 nice -n 19 unshare --mount --net --uts --ipc --pid --fork --kill-child --propagation private sh ./view.sh "$1"
 rmdir view
}
guard(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|goodix=$(cat /sys/bus/spi/drivers/goodix-berlin-spi/spi0.0/power/wakeup)"
 for service in mce sensorfwd dsme-server pulseaudio lipstick usb_moded;do
  p=$(pidof "$service") ||return 1
  echo "process=$service|pid=$p|ticks=$(awk '{print $22}' /proc/"$p"/stat)"
 done
 for k in als_enabled als_autobrightness display_brightness;do
  val=$(busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_config o "/system/osso/dsm/display/$k") ||return 1
  echo "setting=$k|value=$val"
 done
}
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(rpm -q --qf '%{SHA1HEADER}' adaptation-marble-halium-sensors)" = 602d4e70647bcfbcff6bf635ec98fe1f60f5d522 ]
rpm -V --noscripts adaptation-marble-sensorfw-als
echo 'efd058b046b9cf5f0ff62c521808096605e2a1b51d547d9bb317705cb4b05b8f  /usr/share/jolla-settings/pages/display/display.qml
99bfa8085919f10cd8d81c4643d955ca1ffbd9e263c6604881524d33147a7b97  /etc/sensorfw/primaryuse.conf'|sha256sum -c -
for f in "$ini" "$cfg";do [ "$(readlink -f "${f%/*}")" = "${f%/*}" ] && [ ! -L "$f" ] ||exit 9;done
before=$(guard)
echo "$before"
tmp=$(mktemp -d /run/mbl-channels.XXXXXXXX)
case "$tmp" in /run/mbl-channels.????????) ;; *)exit 11;;esac
cd "$tmp"
pending=0
query(){ rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort; }
original(){ [ "$(query|sha256sum|cut -c1-64)" = "$old" ] && [ ! -e "$cfg" ] && [ ! -e "$ini" ]; }
present(){
 [ "$(rpm -q --qf '%{NEVRA}|%{SHA1HEADER}' "$pkg")" = "$rel|$header" ] &&
 [ "$(query |grep -Fvx "$rel|$header" |sha256sum|cut -c1-64)" = "$old" ] &&
 rpm -V --noscripts "$pkg" && files ''
}
files(){
 echo "ce401f6c8d572dce289051c655b706eef6ebb5b8bb399970cb346a18b0d65e72  $1$ini
9653a55834115af24d4587dd304e4967429b0aafd23da144914cf7ea845f0b04  $1$cfg"|sha256sum -c -
}
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 if [ "$pending" = 1 ];then
  if present;then rpm -e --noscripts --notriggers "$pkg" ||rc=81;fi
  original ||rc=82
  echo "aborted=1|rollback=$rc"
 fi
 cd /
 rm -rf -- "$tmp"
 [ ! -e "$tmp" ] && [ "$before" = "$(guard)" ] ||rc=83
 echo "cleanup=$rc|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|end=$(cat /proc/sys/kernel/random/boot_id)"
 exit "$rc"
}
trap finish EXIT
trap 'exit 92' HUP TERM INT
base64 -d <<'END_DATA' |tar -xf -
ARCHIVE_DATA
END_DATA
echo '9d36d37c3387aa48a1866c31bd40b4212e1d40c37811778e8d4e30acfcced0c2  inventory.rpm
870b160a858bb0b7492ee5a65af999cd135197e7a099c1d981ee321265ba3112  qmlscene
MANIFEST_HASH  manifest'|sha256sum -c -
sha256sum -c manifest
[ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' inventory.rpm)" = "$rel|$header" ]
[ -z "$(rpm -qp --scripts inventory.rpm)" ] && [ -z "$(rpm -qp --triggers inventory.rpm)" ] && [ -z "$(rpm -qp --filetriggers inventory.rpm)" ]
echo "candidate=$rel|header=$header|mode=$mode"
case "$mode" in
 trial)
 original
 rpm -i --test --noscripts --notriggers inventory.rpm
 mkdir -p test/var/lib/rpm
 db(){ taskset -c 0 nice -n 19 rpm --root "$tmp/test" --dbpath /var/lib/rpm "$@"; }
 taskset -c 0 nice -n 19 rpmdb --exportdb >copy
 taskset -c 0 nice -n 19 rpmdb --root "$tmp/test" --dbpath /var/lib/rpm --importdb <copy
 db -i --noscripts --notriggers inventory.rpm
 db -V --noscripts "$pkg"
 files "$tmp/test"
 view trial
 db -e --noscripts --notriggers "$pkg"
 [ ! -e "test$cfg" ] && [ ! -e "test$ini" ]
 [ "$(db -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum|cut -c1-64)" = "$old" ]
 original
 echo 'trial=pass|installed_and_removed=1|unchanged=796'
 ;;
 install)
 original
 rpm -i --test --noscripts --notriggers inventory.rpm
 ssu-sysinfo -f |sort >features
 ! grep -qx Feature_LightSensor features ||exit 42
 pending=1
 rpm -i --noscripts --notriggers inventory.rpm
 present
 rpm -e --test --noscripts --notriggers "$pkg"
 { cat features;echo Feature_LightSensor; }|sort > expected
 ssu-sysinfo -f |sort > observed
 cmp expected observed
 view profile
 [ "$before" = "$(guard)" ]
 echo "profile=installed|rollback_test=pass|ssu=$(wc -l < observed)|header_set=$(query|sha256sum|cut -c1-64)|unchanged=796"
 pending=0
 ;;
 undo)
 present
 rpm -e --test --noscripts --notriggers "$pkg"
 rpm -e --noscripts --notriggers "$pkg"
 original
 view restored
 echo 'profile=removed|files=0'
 ;;
 *)exit 12;;
esac
