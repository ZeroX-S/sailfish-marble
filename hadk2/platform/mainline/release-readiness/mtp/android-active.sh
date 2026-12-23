#!/bin/sh
# Inspect resolved init sources and the effective Android mount namespace.
# No service calls except bounded getprop reads of the named USB state values.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
pid=$(lxc-info -n android -pH)
echo "boot=$boot"
echo "android_pid=$pid"
[ "$(cat /proc/"$pid"/comm)" = init ]
awk '$5 ~ /^\/(config|sys|dev\/usb-ffs)(\/|$)/ && $6~/^rw,/ && $5~/usb|udc|config|typec|gadget/ {print "usb_rw_mount="$5}
    / - configfs / {print "configfs_mount="$5}' "/proc/$pid/mountinfo"
/usr/libexec/marble-official/busybox timeout -k 1 18 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
export PATH=/system/bin
for key in ro.hardware ro.boot.hardware ro.zygote ro.boot.init_rc ro.build.version.sdk init.svc.adbd init.svc.usbd init.svc.vendor.usb-hal-1-1 init.svc.vendor.usb-hal-1-2 init.svc.vendor.usb-hal-1-3 init.svc.vendor.usb-gadget-hal-1-2 init.svc.vendor.usb-gadget-hal-1-0;do
 echo "property=$key|$(getprop "$key")"
done
for f in /init.rc /init.environ.rc /init.unknown.rc /vendor/etc/init/hw/init.unknown.rc /system/etc/init/hw/init.rc /system/etc/init/init.disabled.rc /system/etc/init/init.halium.rc /vendor/etc/init/hw/init.qcom.rc /vendor/etc/init/hw/init.qcom.usb.rc /vendor/etc/init/android.hardware.usb@1.2-service-qti.rc /system/etc/init/usbd.rc;do
 if [ -f "$f" ];then
    sha256sum "$f"
    awk -v path="$f" '
     $1=="import" && $2~/\.rc/ {print "import=" path "|" $2}
     $1=="service" {select=$2~/^vendor\.usb|^adbd$|^usbd$/;name=$2;if(select)print "declaration=" path "|" name "|" $3;next}
     /^[^ #\t]/ {select=0}
     select && ($1=="disabled"||$1=="override"||$1=="oneshot"||$1=="class") {print "flag=" name "|" $1 "|" $2}' "$f"
 else echo "not_found=$f";fi
done
for dir in /system/etc/init /system_ext/etc/init /vendor/etc/init /odm/etc/init /product/etc/init /apex/*/etc/init;do
 [ -d "$dir" ] || continue
 for f in "$dir"/*.rc;do
  [ -f "$f" ] || continue
  awk -v src="$f" '$1=="import" && $2~/[.]rc$/ {print "direct_import=" src "|" $2}' "$f"
 done
done
for p in /config /sys/kernel/config /config/usb_gadget/g1/UDC /sys/kernel/config/usb_gadget/g1/UDC /sys/class/android_usb/android0/enable /dev/usb-ffs/adb/ep0 /dev/usb-ffs/mtp/ep0 /sys/class/udc/a600000.usb/state /sys/class/usb_role/*/role;do
 present=0;canwrite=0
 [ ! -e "$p" ] || present=1
 [ ! -w "$p" ] || canwrite=1
 echo "access=$p|present=$present|writable=$canwrite"
done
for svc in /system/bin/usbd_DISABLED /system/bin/adbd /system/bin/usbd;do
 if [ -x "$svc" ];then echo "binary=$svc|present=1";else echo "binary=$svc|present=0";fi
done
echo "visible_gadget_count=$(find /sys/kernel/config/usb_gadget /config/usb_gadget -name UDC 2>/dev/null|wc -l)"
echo "usb_processes=$(ps -A -o NAME |grep -E '^(usbd|adbd|android.hardware.usb.*)$'|wc -l)"
EOS
[ "$(lxc-info -n android -pH)" = "$pid" ]
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
