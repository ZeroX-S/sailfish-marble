#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
lxc-info --help | head -24
command -v lxc-info
rpm -qf "$(command -v lxc-info)"
for f in /dev/ipa /dev/ipa_nat /dev/ipacm /dev/ipa_ipv6ct /dev/wwan0qmi0 /sys/class/net/rmnet_ipa0;do
 if [ -e "$f" ];then echo "present=$f";else echo "missing=$f";fi
done
echo "ipa_driver=$(ls /sys/bus/platform/drivers/ipa 2>/dev/null | grep -c '[.]ipa$'||:)"
echo "probe_display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
/usr/libexec/marble-official/busybox timeout -k 1 12 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for k in ro.boot.fstab_suffix ro.boot.hardware ro.boot.hardware.platform ro.hardware ro.hardware.platform ro.crypto.state ro.zygote init.svc.vendor.audio-hal init.svc.gnss_service init.svc.vendor.camera-provider-2-7 init.svc.vendor.sensors-hal-2-1-multihal;do
 echo "property=$k|$(getprop "$k")"
done
for f in /system/bin/app_process64 /vendor/bin/ipacm /system/vendor/bin/ipacm /vendor/bin/hw/android.hardware.health@2.1-service /vendor/bin/hw/android.hardware.audio.service_64 /vendor/bin/hw/vendor.qti.camera.provider@2.7-service_64 /vendor/bin/hw/android.hardware.sensors@2.1-service.multihal /vendor/bin/hw/android.hardware.gnss-aidl-service-qti;do
 if [ -x "$f" ];then echo "exec_exists=$f";else echo "exec_absent=$f";fi
done
for n in 1 2;do
 echo "sample=$n|t=$(cut -d' ' -f1 /proc/uptime)|ipa=$(getprop init.svc.vendor.ipacm)|ipa_pid=$(getprop init.svc_debug_pid.vendor.ipacm)|slot=$(getprop init.svc.vendor.boot-hal-1-2)|slot_pid=$(getprop init.svc_debug_pid.vendor.boot-hal-1-2)"
 [ "$n" = 2 ] ||sleep 6
done
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
