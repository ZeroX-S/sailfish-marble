#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
sha256sum /usr/libexec/marble-official/start-android /run/marble-hwc2-prepare/android.conf
sha256sum /etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf
cat /etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf
/usr/libexec/marble-official/busybox timeout -k 1 8 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for f in /vendor/etc/init/android.hardware.boot@1.2-service.rc /system/etc/init/init.halium.rc;do
 echo "file_begin=$f";cat "$f";echo "file_end=$f"
done
for path in /data/vendor_de/0/fpdata /data/system/users/0 /data/phh/empty_dir /data/vendor/health /data/unencrypted /dev/kmsg /dev/block/bootdevice /dev/block/by-name/misc;do
 if [ -e "$path" ];then echo "exists=$path";else echo "missing=$path";fi
done
for f in /vendor/etc/vintf/manifest.xml /vendor/etc/vintf/manifest/android.hardware.boot*.xml /vendor/manifest.xml;do
 [ -e "$f" ] && grep -in -C1 '<name>android.hardware.boot</name>' "$f" ||:
done
getprop |grep -E '^\[init.svc\.'|cut -d: -f2|sort |uniq -c
for k in init.svc.health-hal-2-1 init.svc.vendor.ipacm init.svc.vendor.boot-hal-1-2 init.svc_debug_pid.vendor.ipacm init.svc.bootanim init.svc.surfaceflinger init.svc.zygote init.svc.zygote_secondary init.svc.audioserver init.svc.cameraserver;do echo "$k=$(getprop "$k")";done
grep -n -E 'class_start|post-fs-data|trigger .*boot| (start |enable )?(.*boot|.*(zygote|hal|health))' /system/etc/init/hw/init.rc |grep -E 'post-fs-data|class_start|trigger [a-z_-]*boot| (start|enable) (zygote|hal|health)' |head -33
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
