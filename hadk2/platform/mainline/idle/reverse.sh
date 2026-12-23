#!/bin/sh
# Rehearse only the ten touched packages under a non-live --root.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ] ||exit 15
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 640000 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
bb=/usr/libexec/marble-official/busybox
current=45baf6ed569125dd238d64801dd1c88a5170a532ee7ef79ad513793519cb63f1
prior=13e2f58af1efbf3a70f2ee51e70603520a3f13e977fb71f5e249485df2c83822
inv=cc61cefadcdcecf5ca2ea6ba5174dee90d920c8e8c4fb501c03958bc2dcd8436
als=ee6e65ef832fc74b350a04f0b3677b90b971a9984cb46fa4d26220cf7afaf82b
ims=9dc2267040a7369a6136a379f3b88f84cef864481ddd6d05d49334ebe9cdbc21
initial=4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3
qf='%{NEVRA}|%{SHA1HEADER}\n'
stamp(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|pid=$(pidof lipstick)|pulse=$(pidof pulseaudio)|sensors=$(pidof sensorfwd)|mce=$(pidof mce)|policy=$(systemctl show marble-ims-ipv6-policy -p MainPID --value)"
 rpm -qa --qf "$qf"|sort|sha256sum
}
before=$(stamp)
echo "$before"
[ "$(rpm -qa --qf "$qf"|sort|sha256sum|cut -c1-64)" = "$current" ]
w=$(mktemp -d /run/mbl-reverse.XXXXXXXX)
case "$w" in /run/mbl-reverse.????????) ;; *)exit 16;;esac
cd "$w"
finish(){
 rc=$?
 trap - EXIT HUP TERM INT
 cd /
 rm -rf -- "$w"
 [ ! -e "$w" ] && [ "$before" = "$(stamp)" ] ||rc=80
 echo "cleanup=$rc|services_unchanged=1|bl_power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 exit "$rc"
}
trap finish EXIT
trap 'exit 87' HUP TERM INT
tar -xf "$PROBE"
echo '1a6da14fc3fe3757d2b01a533d312c2a4e4bcdd55b299cc251ed0aa4276150af  hybris.tar
c9f9eadbbd1cde7f9eefa9406f4a6d087a6653240fb0a170cd68223eebb9f4c7  egl.rpm
a86b2e02159ce1397298702acec4ef6a82e2c6bdcc26d73c2111b444a416daca  ims.rpm
9d36d37c3387aa48a1866c31bd40b4212e1d40c37811778e8d4e30acfcced0c2  inventory.rpm
35decd8c1270a8def5f472454e0b0b661fd3978fd2bcf51ee1ea81391cb37c67  als.rpm
16eb517af3af8dff4cf7d1722a1d2af5723ab499a211f035f3006f5c22933e59  previous.rpm'|sha256sum -c -
tar -xf hybris.tar
"$bb" sha256sum -s -c SHA256SUMS
dbroot=$w/database
mkdir -p "$dbroot/var/lib/rpm"
taskset -c 0 nice -n 19 rpmdb --exportdb >copy
taskset -c 0 nice -n 19 rpmdb --root "$dbroot" --dbpath /var/lib/rpm --importdb <copy
db(){
 [ "$PWD" = "$w" ] && [ "$(readlink -f "$dbroot")" = "$w/database" ] && [ "$(findmnt -nro FSTYPE --target "$dbroot")" = tmpfs ] ||exit 23
 case "$1" in
  -qa) ;;
  -V) set -- "$@" --noscripts;;
  -U|-e) set -- "$@" --noscripts --notriggers;;
  *)exit 24;;
 esac
 "$bb" timeout -k 2 15 taskset -c 0 nice -n 19 rpm --root "$dbroot" --dbpath /var/lib/rpm "$@"
}
stage(){
 db -qa --qf "$qf"|sort > image
 echo "stage=$1|count=$(wc -l <image)|digest=$(sha256sum image|cut -c1-64)"
 [ "$(sha256sum image|cut -c1-64)" = "$2" ]
}
grp='libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libhardware libhybris-libsync libhybris-libwayland-egl'
db -U --replacepkgs new/*.rpm als.rpm egl.rpm inventory.rpm ims.rpm
db -V $grp adaptation-marble-sensor-inventory adaptation-marble-sensorfw-als adaptation-marble-egl-subdriver adaptation-marble-ims-events
stage live "$current"
db -U --oldpackage old/*.rpm
db -V $grp
stage official "$prior"
db -e adaptation-marble-egl-subdriver
[ ! -e "$dbroot/usr/libexec/droid-hybris" ]
stage original-egl "$inv"
if db -U --test --oldpackage previous.rpm >deny 2>&1;then exit 25;fi
grep -q 'adaptation-marble-sensorfw-als' deny
echo 'rejected=als-before-feature-removal'
db -e adaptation-marble-sensor-inventory
stage removed-profile "$als"
db -U --oldpackage previous.rpm
db -V adaptation-marble-sensorfw-als
stage initial-light "$ims"
db -e adaptation-marble-ims-events
stage initial "$initial"
echo 'ordered_reverse=passed|touched=10|scope=tmpfs|scriptlets=0|production_revert=0'
