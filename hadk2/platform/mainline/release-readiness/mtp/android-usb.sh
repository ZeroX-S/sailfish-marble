#!/bin/sh
# Read only running namespace and USB-specific Android init declarations.
# Do not read product identifiers, hardware serial numbers or user settings.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
[ "$(lxc-info -n android -sH)" = RUNNING ]
pid=$(lxc-info -n android -pH)
case "$pid" in ''|*[!0-9]*) exit 3;;esac
echo "android_pid=$pid"
base=/proc/$pid/root
[ "$(cat /proc/"$pid"/comm)" = init ]
awk '$5=="/config"||$5=="/sys"||$5=="/sys/kernel/config"||$5=="/dev/usb-ffs" {print "android_mount="$5"|flags="$6}' "/proc/$pid/mountinfo"
for path in /config/usb_gadget/g1/UDC /sys/kernel/config/usb_gadget/g1/UDC /sys/class/android_usb/android0/enable /dev/usb-ffs/adb/ep0 /dev/usb-ffs/mtp/ep0 /sys/class/udc/a600000.usb/state /sys/class/usb_role;do
 a=0;h=0;cmp=0
 [ ! -e "$base$path" ] || a=1
 [ ! -e "$path" ] || h=1
 if [ "$a:$h" = '1:1' ] && [ "$(stat -Lc '%d:%i' "$base$path")" = "$(stat -Lc '%d:%i' "$path")" ];then cmp=1;fi
 echo "node=$path|android=$a|host=$h|same=$cmp"
done
bb=/usr/libexec/marble-official/busybox
for key in ro.build.version.sdk init.svc.adbd init.svc.vendor.usb-gadget-hal-1-2 init.svc.vendor.usb-hal-1-3 sys.usb.config sys.usb.state sys.usb.configfs sys.usb.ffs.ready sys.usb.controller;do
 value=$("$bb" timeout -k 1 4 lxc-attach -n android --clear-env -- /system/bin/getprop "$key" </dev/null)
 echo "android=$key|value=$value"
done
echo "adbd_processes=$(pidof adbd|wc -w)"
echo "usb_moded=$(systemctl show usb-moded -p MainPID --value)"
echo "host_udc=$(cat /sys/kernel/config/usb_gadget/g1/UDC)"
echo "host_state=$(cat /sys/class/udc/a600000.usb/state)"
echo "container_cfg=$(awk '$5=="/config" {n++} END {print n+0}' /proc/"$pid"/mountinfo)"
echo "files_begin=1"
# Limit inspection to init sources, never dump parameters, environment or values.
"$bb" timeout -k 1 18 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
export PATH=/system/bin
for path in /init*.rc /system/etc/init/*.rc /system/etc/init/hw/*.rc /vendor/etc/init/*.rc /vendor/etc/init/hw/*.rc /odm/etc/init/*.rc /product/etc/init/*.rc /system_ext/etc/init/*.rc; do
 [ -f "$path" ] ||continue
 printf 'input=%s\n' "$path"
 awk -v file="$path" '
 /^[ \t]*#/ {next}
 $1=="import" && $2~/usb|adbd/ {print "import=" file "|" NR "|" $2;next}
 $1=="service" && $2~/usb|adbd/ {print "service=" file "|" NR "|" $2;next}
 $0~/\/config\/usb_gadget|\/sys\/kernel\/config|android_usb|\/dev\/usb-ffs|sys\.usb\.|persist\.sys\.usb\.|[ \t]adbd([ \t]|$)/ {
     if ($1=="on") k="trigger";
     else if ($1=="write" || $1=="mkdir" || $1=="mount" || $1=="symlink" || $1=="rmdir" || $1=="rm" || $1=="chmod" || $1=="chown") k="node";
     else if ($1=="setprop") k="property";
     else k="other";
     print "rule=" file "|" NR "|" k "|" $1
 }' "$path"
done
EOS
[ "$(lxc-info -n android -pH)" = "$pid" ]
echo 'files_end=1'
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
