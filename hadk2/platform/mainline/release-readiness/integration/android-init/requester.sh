#!/bin/sh
# Counts from the donor namespace restricted to outstanding HAL requests.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
/usr/libexec/marble-official/busybox timeout -k 1 9 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
getprop |grep '^\[init.svc\.'|grep -Ei 'restarting|boot|health|verif|charg|recovery|vold|snap|update|power|vendor.qti.hardware'|head -31
ps -A -o PID,PPID,NAME |grep -iE 'health|boot|vold|verif|charger|snap|init|hwservicemgr|hwservicemanager|service.manager|update|[aA]ndroid.*battery'|head -31
logcat -d -t 950 -v monotonic '*:I' 2>/dev/null |grep -Ei 'IBootControl|boot-hal-|hardware.boot@|health-hal|hardware.health@|IHealth|bootctl|waitFor(Hw)?Service|HidlServiceManagement|libhidl|healthd|ServiceManagement|wait.*health|wait.*boot'|grep -v 'hwservicemanager:\|I android.hardware.boot@1.2-service:\|E android.hardware.boot@1.2-service:\|ctl.interface_start' |tail -35 |cut -c1-196 ||:
logcat -d -t 900 -v monotonic '*:I' 2>/dev/null |awk '{if ($2~/^[0-9]+$/){a[$2]++}} END{for(i in a)print "tag_count="a[i],i}' |sort -k1.11,1n|tail -15
echo "clock=$(cut -d' ' -f1 /proc/uptime)"
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
