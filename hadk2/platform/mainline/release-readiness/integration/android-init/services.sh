#!/bin/sh
# Existing identities, firmware policy and observed startup state only.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
for u in droid-hal-init marble-halium-sensor-hal marble-halium-camera marble-official-gnss marble-halium-modem marble-halium-battery marble-halium-audio-prepare marble-halium-hwc2-session;do
 echo "unit=$u|$(systemctl show "$u" -p MainPID -p NRestarts -p ActiveState -p SubState -p Result|tr '\n' '|')"
done
for f in /dev/ipa /dev/ipa_nat /dev/ipaIpv6CT /dev/ipacm;do
 [ ! -e "$f" ] ||echo "host_has=$f"
done
for p in /run/marble-halium/root/system/bin/on-post-data.sh /run/marble-halium/root/vendor/etc/init/android.hardware.boot@1.2-service.rc /run/marble-halium/root/vendor/etc/init/ipacm.rc;do
 stat -c 'host_source=%n|%u:%g:%a:%s' "$p"
done
echo 'container_inputs'
/usr/libexec/marble-official/busybox timeout -k 1 9 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for target in /system/bin/on-post-data.sh /system/etc/init/hw/init.rc /vendor/etc/init/ipacm.rc /vendor/etc/init/android.hardware.boot@1.2-service.rc /vendor/etc/init/android.hardware.sensors@2.1-service-multihal.rc /vendor/etc/init/android.hardware.gnss-aidl-service-qti.rc /vendor/etc/init/android.hardware.audio.service_64.rc /vendor/etc/init/vendor.qti.camera.provider@2.7-service_64.rc;do
 [ -f "$target" ] && [ ! -L "$target" ] ||exit 29
 sha256sum "$target"
done
ps -A -o PID,PPID,NAME |grep -iE 'sensors@|halium|camera.provider|gnss|service_64|ipacm|modem|bootctl|on-post-data|hwservicemanager'|head -35
for f in /vendor/etc/init/vendor.qti.camera.provider@2.7-service_64.rc /vendor/etc/init/ipacm.rc;do
 awk '$1=="service" || $1=="user" || $1=="class" || $1=="disabled" || $1=="override" || $1=="interface" || $1=="on" || $1=="start" { print }' "$f"
done
echo "elapsed=$(cut -d' ' -f1 /proc/uptime)"
for k in init.svc.vendor.ipacm init.svc_debug_pid.vendor.ipacm;do echo "$k=$(getprop "$k")";done
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
