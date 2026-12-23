#!/bin/sh
# Power telemetry and transitions only. No changes to ConfigFS or the connection.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
date -u '+utc=%FT%TZ'
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 5 journalctl --no-pager -b -u usb-moded.service -n 120 -o short-unix |awk '
 /usb_moded\[[0-9]+\]:/ {
  n++
  line=$0; sub(/^.*usb_moded\[[0-9]+\]: /,"",line)
  if(line~/([Cc]able|[Mm]ode|UDC|charger|disconnect|charging|host|configured|disabled|enabled|warning|[Ff]ailed)/) {
    if (line ~ /^[[:alnum:]_ .,:=()<>\047\[\]+-]+$/ && line !~ /user|uid|gid|addr|serial|login|password/)print "service_event=" $1 "|" substr(line,1,148)
  }
 }END{print "service_entries="n+0}'
"$bb" timeout -k 1 5 journalctl -b -k -n 1800 --no-pager -o short-unix |awk '
 /dwc3|a600000[.]usb|g1:|android_work:|musb|fast charger|usb gadget/ {
   if ($0~/reset|disconnect|configured|suspend|current|speed|failure|connect|vbus/ && $0!~/serial|addr|[Pp]assword/){
     t=$1;sub(/^.*kernel: /,"");print "kernel_event=" t "|" substr($0,1,126)
   }
 }' |tail -22
for p in /sys/class/udc/a600000.usb/state /sys/class/udc/a600000.usb/current_speed /sys/bus/platform/devices/a600000.usb/power/runtime_status /sys/class/power_supply/qcom-battmgr-usb/online /sys/kernel/config/usb_gadget/g1/UDC;do
 [ ! -r "$p" ] || echo "$p=$(cat "$p")"
done
p=/sys/kernel/config/usb_gadget/g1/functions/mass_storage.usb0/lun.0/file
if [ -r "$p" ];then if [ -z "$(cat "$p")" ];then echo 'lun=empty';else echo 'lun=assigned';fi;fi
for m in mode_request get_target_state;do
 echo "$m=$(busctl --system --timeout=2 --auto-start=no call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded "$m")"
done
echo "pid=$(pidof usb_moded)"
sha256sum /usr/sbin/usb_moded
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$b" = "$(cat /proc/sys/kernel/random/boot_id)" ]
