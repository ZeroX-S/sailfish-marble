#!/bin/sh
# Check APEX and version-specific init files not under the ordinary rc folders.
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
g=$(lxc-info -n android -pH)
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$g"
/usr/libexec/marble-official/busybox timeout -k 1 10 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for f in /apex/*/etc/*.rc /apex/*/etc/*.*rc /apex/*/etc/init/*.rc;do
 [ -f "$f" ] && [ ! -L "$f" ] ||continue
 echo "apex=$f"
 sha256sum "$f"
 awk '$1~/^(on|import|service|disabled|oneshot|class|exec|exec_start|exec_background|start|stop|restart|onrestart|class_start|class_restart|trigger|interface)$/ {print $1, $2, $3}' "$f"
done
for f in /system/bin/host_init_verifier /system/bin/init_verifier /system/bin/charger /dev/block/by-name /dev/kmsg /data/vendor_de/0/fpdata /system/bin/bootctl;do
 if [ -e "$f" ];then echo "present=$f";else echo "missing=$f";fi
done
for k in ro.apex.updatable ro.bootmode ro.boot.mode ro.hardware ro.boot.init_rc ro.product.vendor.device ro.build.version.sdk init.svc.media.swcodec init.svc.vendor.qcrild init.svc.vendor.qcrild2 init.svc.loc_launcher init.svc.vendor.netmgrd init.svc.vendor.boot-hal-1-2 init.svc.vendor.ipacm init.svc.health-hal-2-1;do
 echo "property=$k|$(getprop "$k")"
done
for k in hal core main late_start early_hal charger;do
 echo "class_block=$k|$(getprop persist.init.dont_start_class.$k)"
done
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
