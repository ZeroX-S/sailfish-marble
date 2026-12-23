#!/bin/sh
# No property writes. Restrict the output to startup rules and names.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
/usr/libexec/marble-official/busybox timeout -k 1 9 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
cat /vendor/etc/init/ipacm.rc |grep -vE '^(#|$)'
grep -n -iE '(^(on |service )|^[[:space:]]+(disabled|override|oneshot|class ))' /system/etc/init/init.disabled.rc|head -95
for name in /vendor/etc/init/android.hardware.audio.service_64.rc /vendor/etc/init/android.hardware.gnss-aidl-service-qti.rc /vendor/etc/init/android.hardware.sensors@2.1-service-multihal.rc /vendor/etc/init/android.hardware.health@2.1-service.rc;do
 echo "location=$name"
 grep -viE '^(#|$)' "$name" |head -22
done
for f in /system/etc/init/hw/init.rc /system/etc/init/hw/init.zygote64_32.rc /system/etc/init/*.rc /vendor/etc/init/*.rc;do [ -r "$f" ] && echo "$f";done |wc -l
awk '/^(on|service|import) / {id=$0}
$1 ~ /^(start|stop|enable|restart|exec_start|class_start|class_start_post_data)$/ && $2 ~ /^(vendor\.ipacm|vendor\.sensors|vendor\.boot|health|gnss|core$|hal$|main$|late_start$|vendor\.audio-hal)/ {print "action=" FILENAME "|" id "|" $1 "|" $2}
' /system/etc/init/hw/init.rc /system/etc/init/*.rc /vendor/etc/init/*.rc
for file in /system/etc/init/hw/init.rc /system/etc/init/hw/init.zygote64_32.rc;do
 echo "file=$file"
 grep -n -E '^(on (post-fs-data|boot|zygote-start|early-boot|late-init|property:sys.boot_completed)|service zygote)|^    (class_start |trigger (post-fs-data|zygote-start|early-boot|boot))' "$file" ||:
done
getprop init.svc_debug_pid.vendor.ipacm
logcat -d -t 800 -v monotonic '*:I' 2>/dev/null |grep -iE 'ipacm|ipa[._ ](device|driver|not)'|tail -15|cut -c1-168 ||:
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
