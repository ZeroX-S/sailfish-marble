#!/bin/sh
# Only the current-kernel light package. Preserve unrelated services and
# provide the exact original RPM for downgrading if any validation fails.
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
mode=ACTION
case "$mode" in upgrade|downgrade|verify) ;;*)exit 7;;esac
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
name=adaptation-marble-sensorfw-als
bb=/usr/libexec/marble-official/busybox
old=$name-0.15.3-1.aarch64
new=$name-0.15.3-3.aarch64
oldid=b27ca654a7f18caaf1fae7689369360c245e69dc
newid=c08d0993d69bea3d85b64832de58d224b5f50f08
sensor=/usr/lib64/marble-als/libalssensor-qt5.so
mce=/usr/libexec/marble-als/mce
drop=/usr/lib/systemd/system/mce.service.d/99-marble-light.conf
qt=/usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so
[ ! -L /usr/lib64/marble-als ] && [ ! -L /usr/libexec/marble-als ]
[ ! -L /usr/lib/systemd/system/mce.service.d ]
identity(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
 for proc in lipstick pulseaudio dsme-server mce sensorfwd usb_moded;do
    p=$(pidof "$proc");echo "service=$proc|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
 done
}
query(){ rpm -q --qf '%{NEVRA}|%{SHA1HEADER}' "$name"; }
headers(){ rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort; }
valid(){
 [ "$(query)" = "$1|$2" ] && rpm -V --noscripts "$name" > verify && [ ! -s verify ] ||return 1
 if [ "$1" = "$new" ];then
    echo "5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96  $sensor
b9c2ec3a7350d16e16a192ec6c0ffdf32bd6fb86de4f4132314e7d468100a560  $qt
a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d  $mce
ed017cf696473348f484c9fb6e67fdbe26d6c3a33de575b3a5352c01328e604b  $drop" |"$bb" sha256sum -s -c - ||return 1
 else
    for f in "$qt" "$drop" "$mce" /usr/libexec/marble-als /usr/lib64/marble-als/qt5;do
      [ ! -e "$f" ] && [ ! -L "$f" ] ||return 1
    done
    echo "7bb3f8784aab49fcd04beaa392dee253ab97d1c0d5cfa2074e6cef13bcb0b89f  $sensor" |"$bb" sha256sum -s -c - ||return 1
 fi
}
base=$(identity)
echo "$base"
[ "$(pidof mce)" = 335 ]
sensor_pid=$(pidof sensorfwd)
if [ "$mode" = downgrade ];then
 [ "$(readlink /run/systemd/system/sensorfwd.service.d/95-marble-als.conf)" = /dev/null ]
 [ "$(systemctl show sensorfwd -p MainPID --value)" = "$sensor_pid" ]
else
 [ "$sensor_pid" = 7872 ]
fi
[ "$(sha256sum /proc/335/exe|cut -c1-64)" = 0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e ]
[ "$(sha256sum /proc/"$sensor_pid"/root/usr/lib64/sensord-qt5/libalssensor-qt5.so|cut -c1-64)" = 2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c ]
[ "$(systemctl show sensorfwd.service -p ActiveState --value)" = active ]
[ "$(systemctl show mce.service -p ActiveState --value)" = active ]
w=$(mktemp -d /run/mbl-light-live.XXXXXXXX)
case "$w" in /run/mbl-light-live.????????) ;;*)exit 8;;esac
cd "$w"
stage=0
install(){
 "$bb" timeout -k 2 36 taskset -c 0 nice -n 19 rpm -U --notriggers "$@"
}
finish(){
 rc=$?
 trap - EXIT HUP TERM INT
 if [ "$stage" = 1 ];then
    if valid "$new" "$newid" && [ "$base" = "$(identity)" ];then
        install --test --oldpackage old.rpm && install --oldpackage old.rpm && valid "$old" "$oldid" ||rc=83
    fi
    valid "$old" "$oldid" ||rc=84
 fi
 cd /
 rm -rf -- "$w"
 [ "$base" = "$(identity)" ] && [ ! -e "$w" ] ||rc=86
 echo "cleanup=$rc|unchanged_processes=6|end=$(cat /proc/sys/kernel/random/boot_id)"
 exit "$rc"
}
trap finish EXIT
trap 'exit 87' HUP INT TERM
"$bb" timeout -k 2 15 taskset -c 0 nice -n 19 tar -xf -
echo "35decd8c1270a8def5f472454e0b0b661fd3978fd2bcf51ee1ea81391cb37c67  current.rpm
16eb517af3af8dff4cf7d1722a1d2af5723ab499a211f035f3006f5c22933e59  old.rpm"|sha256sum -c -
[ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' old.rpm)" = "$old|$oldid" ]
[ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' current.rpm)" = "$new|$newid" ]
[ -z "$(rpm -qp --triggers current.rpm)" ] && [ -z "$(rpm -qp --filetriggers current.rpm)" ]
headers > before
[ "$(wc -l < before)" = 796 ]
if [ "$mode" = downgrade ];then
 [ "$(sha256sum before|cut -c1-64)" = ee6e65ef832fc74b350a04f0b3677b90b971a9984cb46fa4d26220cf7afaf82b ]
 valid "$new" "$newid"
 install --test --oldpackage old.rpm
 install --oldpackage old.rpm
 valid "$old" "$oldid"
 systemctl daemon-reload
else
 [ "$(sha256sum before|cut -c1-64)" = 9dc2267040a7369a6136a379f3b88f84cef864481ddd6d05d49334ebe9cdbc21 ]
 valid "$old" "$oldid"
 install --test current.rpm
 echo "preflight=verified|source=$old|target=$new"
 [ "$mode" = verify ] && exit 0
 stage=1
 install current.rpm
 valid "$new" "$newid"
 install --test --oldpackage old.rpm
fi
headers > after
grep -v "^$name-" before > untouched
grep -v "^$name-" after |cmp - untouched
[ "$(wc -l < untouched)" = 795 ]
[ "$(wc -l < after)" = 796 ]
[ "$base" = "$(identity)" ]
stage=0
echo "installed=$(query)|unrelated=795|services_restarted=0|fingerprint=$(sha256sum after|cut -c1-64)"
