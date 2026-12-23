#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
/usr/libexec/marble-official/busybox timeout -k 1 12 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for pid in 114 90 7579 46;do
 [ -r "/proc/$pid/comm" ] ||continue
 echo "process=$pid|name=$(cat "/proc/$pid/comm")|parent=$(awk '/^PPid:/{print $2}' "/proc/$pid/status")|start=$(awk '{print $22}' "/proc/$pid/stat")"
 readlink "/proc/$pid/exe" ||:
 tr '\000' '\n' < "/proc/$pid/cmdline" |grep -E '^(/(system|vendor)/(bin|etc|libexec)/[-a-zA-Z_0-9./@]+|bootctl|mark-boot-successful|is-slot-marked-successful|get-current-slot|is-slot-bootable|get-number-slots)$' |head -6 ||:
done
file=/system/bin/on-post-data.sh
[ -f "$file" ] && [ ! -L "$file" ]
sha256sum "$file" /vendor/etc/init/android.hardware.boot@1.2-service.rc
stat -c '%a:%u:%g %n' "$file" /vendor/etc/init/android.hardware.boot@1.2-service.rc
cat "$file"
echo '---'
grep -B2 -A5 'on-post-data' /system/etc/init/init.halium.rc ||:
grep -E '^(on |service |    class_start)' /system/etc/init/init.halium.rc|head -34
for k in init.svc.vendor.boot-hal-1-2 init.svc.vendor.ipacm init.svc_debug_pid.vendor.ipacm;do echo "$k=$(getprop "$k")";done
echo "health_thread=$(cat /proc/7579/task/11743/comm 2>/dev/null || echo absent)"
echo "ipacm=$(getprop init.svc_debug_pid.vendor.ipacm)"
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
