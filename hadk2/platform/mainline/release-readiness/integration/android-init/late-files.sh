#!/bin/sh
# Confirm the names and class triggers of paths that require explicit review.
# No action in these files will be run.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
/usr/libexec/marble-official/busybox timeout -k 1 9 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for f in /init.environ.rc /vendor/etc/init/vendor_flash_recovery.rc /vendor/etc/init/minidump.rc /system/etc/init/hw/init.zygote64_32.rc /system/etc/init/camera_service.rc /vendor/etc/init/init.qti.display_boot.rc /vendor/etc/init/init.vendor.sensors.rc;do
 sha256sum "$f" ||continue
 echo "begin=$f"
 awk '$1=="on" || $1=="import" || $1=="disabled" || $1=="critical" || $1=="oneshot" || $1=="class" || $1=="start" || $1=="stop" || $1=="exec" || $1=="exec_background" || $1=="trigger" || $1=="interface" || $1=="service" {print $1"|"$2"|"$3}' "$f"
 echo "finish=$f"
done
for f in /vendor/bin/install-recovery.sh /vendor/bin/poweroffm64 /system/bin/app_process32 /system/bin/app_process64 /system/bin/micshm.sh /vendor/bin/init.qti.write.sh /system/bin/recovery-persist /system/bin/clean_scratch_files;do
 if [ -x "$f" ];then echo "executable=$f";else echo "not_executable=$f";fi
done
for name in vendor_flash_recovery poweroffm64 zygote zygote_secondary vendor.diag-router vendor.ipacm qti_display_boot;do
 echo "effective=$name|$(getprop init.svc.$name)"
done
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
