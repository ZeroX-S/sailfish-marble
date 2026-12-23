#!/bin/sh
# One explicitly non-installing transaction in a copy of the RPM database.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
boot=717ffe79-92d6-44ea-80ed-e52a7fd3abc7
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(findmnt -n -o FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 850000 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2000000 ]
bb=/usr/libexec/marble-official/busybox
dir=/usr/share/csd/settings.d
device(){
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] && [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
 [ ! -e /usr/bin/csd ] && [ ! -e /usr/libexec/csd ] && [ ! -e /usr/share/applications/csd.desktop ]
 [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
 [ -z "$(pidof csd ||:)" ]
 echo "$boot|lipstick=$(pidof lipstick)|pulse=$(pidof pulseaudio)|mce=$(pidof mce)|sensorfwd=$(pidof sensorfwd)|screen=4"
}
pre=$(device)
for q in /run/marble-device-map.* /run/marble-alscc.* /run/marble-photo.*;do [ ! -e "$q" ] && [ ! -L "$q" ];done
work=$(mktemp -d /run/marble-device-map.XXXXXXXX)
case "$work" in /run/marble-device-map.????????) ;;*)exit 24;;esac
trap 'cd /; rm -rf -- "$work"' EXIT
cd "$work"
echo "before=$pre"
"$bb" timeout -k 2 92 tar -xf -
echo 'PIN  receipt' |sha256sum -c -
sha256sum -c receipt
[ "$(find . -type f|wc -l)" = 6 ]
[ "$(device)" = "$pre" ]
(cd "$dir";sha256sum -c "$work/settings.sha256")
ssu-sysinfo -f |sort|tr '\n' ',' > full
ssu-sysinfo -k |sort|tr '\n' ',' > keymap
echo "expected=$(cat full)|keys=$(cat keymap)"
"$bb" timeout -k 1 20 unshare --mount --net --ipc --uts --pid --fork --kill-child --propagation private sh ./replay.sh
[ ! -e "$work/private/all" ]
[ "$(device)" = "$pre" ]
(cd "$dir";sha256sum -c "$work/settings.sha256")
for f in csd.rpm content.rpm plugin.rpm;do
 rpm -K --nosignature "$f"
 rpm -qp --qf 'input=%{NEVRA}|%{SHA1HEADER}\n' "$f"
done
[ "$(rpm -qp --qf '%{NEVRA}' csd.rpm)" = csd-1.0.35-1.47.1.jolla.aarch64 ]
[ "$(rpm -qp --qf '%{NEVRA}' content.rpm)" = csd-content-default-0.2.0-1.2.1.jolla.noarch ]
rpm -qp --provides content.rpm |grep -E '^csd-content($| )'
rpm -qp --scripts csd.rpm |awk '/scriptlet|^preinstall|^postinstall|^preuninstall|^postuninstall/{print "hook="$1} /setcap/{c++} /add-oneshot/{a++} END{print "script_refs=setcap:"c+0"|oneshot:"a+0}'
"$bb" timeout -k 1 10 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort > stock
[ "$(wc -l < stock)" = 795 ]
dbroot=$work/check-only
mkdir -p "$dbroot/var/lib/rpm"
"$bb" timeout -k 2 15 rpmdb --exportdb > headers
"$bb" timeout -k 2 15 rpmdb --root "$dbroot" --dbpath /var/lib/rpm --importdb < headers
db(){
 [ "$dbroot" = "$work/check-only" ] && [ ! -L "$dbroot" ] && [ "$(findmnt -nro FSTYPE --target "$dbroot")" = tmpfs ] ||exit 37
 case "$1" in -qa) ;; --test) [ "$2" = -i ] ||exit 38;;*)exit 39;;esac
 "$bb" timeout -k 2 20 rpm --root "$dbroot" --dbpath /var/lib/rpm "$@"
}
same(){
 db -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort > trial
 cmp stock trial
 [ ! -e "$dbroot/usr" ] && [ ! -e "$dbroot/etc/mce" ]
}
same
[ "$(rpm -qp --qf '%{NEVRA}' plugin.rpm)" = qt5-qtmultimedia-plugin-mediaservice-gstmediacapture-5.6.2+git35-1.14.1.jolla.aarch64 ]
rpm -qpl plugin.rpm |head -8
for mode in single full complete;do
 set -- "$work/csd.rpm"
 if [ "$mode" != single ];then set -- "$@" "$work/content.rpm";fi
 if [ "$mode" = complete ];then set -- "$@" "$work/plugin.rpm";fi
 rc=0
 db --test -i --noscripts --notriggers "$@" > "$mode.out" 2>&1 ||rc=$?
 echo "solver=$mode|rc=$rc"
 head -30 "$mode.out" |cut -c1-196
 case "$mode" in
 single) [ "$rc" = 1 ] && grep -q 'csd-content is needed' "$mode.out" && grep -q 'gstmediacapture is needed' "$mode.out" ||exit 61;;
 full) [ "$rc" = 2 ] && grep -q 'gstmediacapture is needed' "$mode.out" ||exit 62;;
 complete) [ "$rc" = 0 ] ||exit 63;;
 esac
 same
done
"$bb" timeout -k 2 10 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|cmp - stock
ssu-sysinfo -f|sort|tr '\n' ','|cmp - full
ssu-sysinfo -k|sort|tr '\n' ','|cmp - keymap
[ "$(device)" = "$pre" ]
cd /
rm -rf -- "$work"
trap - EXIT
[ ! -e "$work" ]
echo "after=$pre"
echo 'test_only=yes|launch=0|scripts=0|production_writes=0|headers=795|cleaned=yes'
