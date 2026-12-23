#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
g=$(lxc-info -pH -n android)
[ "$(cat "/proc/$g/comm")" = init ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$g"
b=/usr/libexec/marble-official/busybox
"$b" --list |grep -E '^((chroot|setuidgid|chpst|env|setpriv|nsenter|timeout|usleep|true|false|setgid))$'
capsh --help 2>&1|grep -E 'shell|uid|gid|chroot|groups|no-new' || :
"$b" setpriv --help 2>&1|head -12||:
sha256sum "$b"
r=/proc/$g/root
for f in /apex/com.android.runtime/bin/linker64 /system/bin/toybox /system/bin/dumpsys /system/bin/hwservicemanager /system/bin/lshal /system/bin/hidl_test /system/bin/healthd /vendor/bin/hw/android.hardware.health@2.1-service /system/lib64/libhidlbase.so /vendor/etc/init/android.hardware.health@2.1-service.rc /vendor/etc/vintf/manifest/android.hardware.health@2.1.xml;do
 [ ! -f "$r$f" ] || sha256sum "$r$f"
done
cat "$r/vendor/etc/vintf/manifest/android.hardware.health@2.1.xml"
echo "namespaces"
for file in /dev/binder /dev/hwbinder /dev/vndbinder;do stat -Lc "$file %t:%T %a" "$file";done
ls -d "$r"/vendor/lib*/hw/android.hardware.health* "$r"/vendor/lib*/android.hardware.health* 2>/dev/null |head -16 ||:
findmnt -nr -o FSTYPE,TARGET,PROPAGATION --target /run
cat /sys/class/power_supply/qcom-battmgr-bat/capacity
for attr in /sys/class/power_supply/qcom-battmgr-bat/temp /sys/class/power_supply/qcom-battmgr-bat/voltage_now /sys/class/power_supply/qcom-battmgr-usb/online;do
 [ ! -f "$attr" ] || stat -Lc '%n %a %u:%g' "$attr"
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
