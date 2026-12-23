#!/bin/sh
# Read-only boundary. No access to audio streams, sensor subscriptions or a real home.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$boot" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
echo "boot=$boot|os=5.3.0.26|kernel=$(uname -r)|board=marble"
for name in lipstick pulseaudio mce sensorfwd usb_moded hwservicemanager dsme-server systemd-journald;do
 p=$(pidof "$name")
 echo "process=$name|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
done
[ "$(lxc-info -n android -pH)" = 1445 ]
echo "android=1445|ticks=$(awk '{print $22}' /proc/1445/stat)|state=$(lxc-info -n android -sH)"
for n in droid-hal-init marble-official-gnss marble-halium-modem marble-halium-camera marble-ims-ipv6-policy connman ofono;do
 data=$(systemctl show "$n.service" -p MainPID -p ActiveState -p NRestarts)
 echo "$data" |grep -Fxq ActiveState=active
 echo "$data" |grep -Fxq NRestarts=0
 echo "owner=$n|pid=$(echo "$data"|sed -n 's/^MainPID=//p')|restarts=0"
done
for p in /run/mbl-clean10.* /run/mbl-input10.* /run/mbl-estage.* /run/mbl-rpm9.* /run/marble-alscc.* /marble-trial10 /run/marble-halium/hardware-policy /usr/libexec/marble-policy-launch;do
 [ ! -e "$p" ] && [ ! -L "$p" ] ||exit 12
done
if grep -E '/(mbl-input10|mbl-clean10|mbl-estage|mbl-rpm9|marble-alscc)[.]' /proc/self/mountinfo >/dev/null;then exit 13;fi
test -z "$(awk '$1=="Uid:"&&$2>=500000&&$2<565536{print FILENAME}' /proc/[0-9]*/status 2>/dev/null||:)"
bb=/usr/libexec/marble-official/busybox
echo "headers=$("$bb" timeout -k 1 10 taskset -c 0 nice -n 19 rpm -qa|wc -l)"
echo "digest=$("$bb" timeout -k 1 10 taskset -c 0 nice -n 19 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum|cut -d' ' -f1)"
sha256sum -c - <<'PINS'
314e6bcf61478884d1c44b986c2a34cb44cb618abb506b1e5cc0b5f241671982  /run/marble-halium/android.conf
30ff02640337c586b8f3d1e39485afe25a12f42b86e68fcd5399e86eef4d9409  /usr/libexec/marble-official/start-android
796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08  /proc/1445/root/vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
PINS
echo "temporary_paths=0|temporary_mounts=0|candidate_installed=0|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(systemctl --failed --no-legend|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
