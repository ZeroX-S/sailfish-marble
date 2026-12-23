#!/bin/sh
# One unloaded observer only, tested current kernel only. No service reload.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
mode=${1:-check}
case "$mode" in check|install-unloaded|rollback-unloaded) ;; *)exit 5;;esac
n=adaptation-marble-dsme-temperature
old=$n-0.1-1.aarch64
new=$n-0.1-1.current2.aarch64
header1=10e017bcaa57913de104a7eafcd8c84771331eb8
header2=69853de64eb4718c820424c11c37cc44e3dbd58d
old_digest=53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225
new_digest=7c383b5c841016c065de7a3e45784153f68f7905ebd15e4ef277e74a39049919
module=/usr/lib64/dsme/marble-thermal.so
cfg=/etc/dsme/modules.conf
bb=/usr/libexec/marble-official/busybox
boot=717ffe79-92d6-44ea-80ed-e52a7fd3abc7
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(uname -r):$(id -u)" = 7.2.8:0 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
grep -Fxq ID=sailfishos /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 750000 ]
[ "$(df -Pk /|awk 'END{print $4}')" -gt 1500000 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)" -ge 50 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
for q in /run/marble-temp-rpm.* /run/marble-obs-disk.* /run/marble-power-cycle.* /run/marble-alscc.* /run/marble-light-package.*;do
 [ ! -e "$q" ] && [ ! -L "$q" ] ||exit 14
done
[ ! -e /usr/lib64/dsme/marble-iphb.so ] && [ ! -L /usr/lib64/dsme/marble-iphb.so ] ||exit 14
inventory(){
 "$bb" timeout -k 1 18 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' > unsorted
 sort unsorted > "$1"
 [ "$(wc -l < "$1")" = 795 ]
}
state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
 echo "failed=$(systemctl --failed --no-legend |wc -l)|bl=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 for p in dsme dsme-server mce hwservicemanager sensorfwd usb_moded lipstick pulseaudio;do
   pid=$(pidof "$p") ||return 1
   echo "process=$p|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
 done
 systemctl show marble-halium-camera -p ActiveState -p MainPID -p NRestarts
 echo "android=$(lxc-info -n android -pH)"
 echo "socket=$(stat -c %d:%i /run/display/wayland-0)"
 rpm -q adaptation-marble-native-aw88263s
}
ready(){
 [ "$(pidof dsme-server)" = 328 ] && [ "$(pidof dsme)" = 327 ] ||return 1
 [ "$(awk '{print $22}' /proc/328/stat)" = 297 ] ||return 1
 [ "$(readlink /proc/328/exe)" = /usr/sbin/dsme-server ] ||return 1
 [ "$(sha256sum /proc/328/exe |cut -d' ' -f1)" = 89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8 ] ||return 1
 awk '/marble-thermal[.]so|marble-iphb[.]so/{active=1}END{exit active?1:0}' /proc/328/maps ||return 1
 [ "$(systemctl --failed --no-legend |wc -l)" -eq 0 ] ||return 1
 [ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ] ||return 1
 systemctl is-active --quiet dsme ||return 1
}
validate(){
 [ "$(rpm -q --qf '%{NEVRA}|%{SHA1HEADER}' "$n")" = "$1|$2" ] ||return 1
 rpm -V --noscripts "$n" dsme adaptation-marble-native-aw88263s ||return 1
 [ "$(sha256sum "$module"|cut -d' ' -f1)" = "$3" ] ||return 1
 [ "$(sha256sum "$cfg"|cut -d' ' -f1)" = 18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691 ] ||return 1
 for path in "$module" "$cfg";do
   [ ! -L "$path" ] && [ -f "$path" ] && [ "$(stat -c %u:%g:%h "$path")" = 0:0:1 ] ||return 1
   [ "$(rpm -qf --qf '%{NAME}' "$path")" = "$n" ] ||return 1
 done
 [ "$(stat -c %a "$module")" = 755 ] && [ "$(stat -c %a "$cfg")" = 644 ] ||return 1
 [ ! -e "$cfg.rpmnew" ] && [ ! -e "$cfg.rpmsave" ] ||return 1
}
ready
pre=$(state)
echo "action=$mode";echo "$pre"
case "$mode" in
 rollback-unloaded)
    base=$new;prior=$header2;prev=$new_digest;from=phone.rpm
    goal=$old;dest=$header1;post=$old_digest;to=base.rpm;;
 *)
    base=$old;prior=$header1;prev=$old_digest;from=base.rpm
    goal=$new;dest=$header2;post=$new_digest;to=phone.rpm;;
esac
validate "$base" "$prior" "$prev"
w=$(mktemp -d /run/marble-obs-disk.XXXXXXXX)
case "$w" in /run/marble-obs-disk.????????) ;;*)exit 35;;esac
started=0
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 if [ "$started" = 1 ];then
   if validate "$base" "$prior" "$prev";then
     echo 'previous=still-installed'
   elif ready && [ "$(rpm -q "$n")" = "$goal" ] &&
        "$bb" timeout -k 2 25 rpm -U --test --oldpackage "$from" &&
        "$bb" timeout -k 2 35 rpm -U --oldpackage "$from" &&
        validate "$base" "$prior" "$prev";then
     echo 'previous=restored'
   else echo 'restore=requires-inspection';rc=80;fi
 fi
 cd /
 rm -rf -- "$w"
 [ ! -e "$w" ] && [ "$pre" = "$(state)" ] ||rc=82
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' HUP INT TERM
cd "$w"
"$bb" timeout -k 1 10 tar -xf -
[ "$(find . -type f|wc -l)" = 2 ] && [ -z "$(find . -type l -print -quit)" ] ||exit 14
sha256sum -c - <<'PINS'
a747e1847e1dd53927449e1da77b23319507a80ea411ea26202454419a46b0a4  base.rpm
43afeca223c34816a0058a23a36fe7062fb55a710a79aeb6a0631dd3d0819e6c  phone.rpm
PINS
for file in base.rpm phone.rpm;do
 rpm -K --nosignature "$file"
 identity=$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' "$file")
 echo "input=$identity"
 case "$file" in
  base.rpm) [ "$identity" = "$old|$header1" ];;
  phone.rpm) [ "$identity" = "$new|$header2" ];;
 esac
 [ "$(rpm -qpl "$file")" = "$(printf '%s\n%s' "$cfg" "$module")" ]
 [ -z "$(rpm -qp --triggers "$file")" ] && [ -z "$(rpm -qp --filetriggers "$file")" ] ||exit 14
 [ "$(rpm -qp --qf '%{POSTIN}|%{PREUN}|%{POSTUN}|%{POSTTRANS}' "$file")" = '(none)|(none)|(none)|(none)' ]
 rpm -qp --qf '%{PREIN}\n' "$file" > "$file.pre"
 sh -n "$file.pre"
done
echo '7d606af851b3f3969070302aa5dcfdbd2cd56c15d10e9f96c11620220acb0430  phone.rpm.pre'|sha256sum -c -
[ "$(rpm -q --filetriggers glibc-common|grep -Fxc '/sbin/ldconfig')" = 2 ]
rpm -V --noscripts glibc-common
echo 'check_both_pre_scripts=begin'
/bin/sh base.rpm.pre 2
/bin/sh phone.rpm.pre 2
inventory before
grep -Fxv "$base|$prior" before > unaffected
[ "$(wc -l < unaffected)" = 794 ]
[ "$(sha256sum unaffected |cut -d' ' -f1)" = 'e52f672ba568cdfb81b7639e18d96dc5285b930b78d2941677a8924efd855dcf' ]
echo "source=$base|sha256=$prev|headers=795|pre=pass|unloaded=1"
"$bb" timeout -k 2 25 rpm -U --test --oldpackage "$to"
ready
validate "$base" "$prior" "$prev"
[ "$pre" = "$(state)" ]
echo 'preflight=pass|candidate=one|paths=2|restart=0'
if [ "$mode" = check ];then exit 0;fi
started=1
"$bb" timeout -k 2 35 rpm -U --oldpackage "$to"
validate "$goal" "$dest" "$post"
ready
"$bb" timeout -k 2 25 rpm -U --test --oldpackage "$from"
inventory after
grep -Fxv "$goal|$dest" after > untouched
cmp unaffected untouched
[ "$pre" = "$(state)" ]
echo "staged=$goal|sha256=$post|headers=795|only_change=1|reverse_simulation=pass|active=0"
started=0
