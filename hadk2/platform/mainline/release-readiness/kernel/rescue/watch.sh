#!/bin/busybox sh
set -eu
bb(){ /bin/busybox "$@"; }
done_lab(){
 rc=$?
 trap - EXIT
 if [ -r /sys/module/usbnet/parameters/trace ];then
  echo "host_trace=$(bb cat /sys/module/usbnet/parameters/trace)"
 fi
 echo "rescue_lab_rc=$rc"
 if [ "$rc" != 0 ];then
  bb ps |bb grep '[u]dhcpd' || :
  bb ip link show dev usb0 || :
  bb cat /proc/net/dev || :
  bb ls /sys/class/net /sys/class/udc /dev/pts /run/marble-ssh 2>/dev/null || :
  bb dmesg |bb grep -E 'marble-usb|marble-lvm2|usb [0-9]|dummy_|[Cc][Dd][Cc]_' |bb tail -22
 fi
 bb poweroff -f
}
trap done_lab EXIT
bb sleep 1
count=0;limit=115
[ "$(bb cat /lab/scenario)" != absent ] || limit=840
while [ "$count" -lt "$limit" ];do
 count=$((count+1))
 if [ -e /run/marble-ssh/dropbear.pid ] && [ -f /sys/class/net/usb1/address ];then break;fi
 bb sleep 0.1
done
echo "host_module=$(bb cat /lab/host-module)"
echo "gadget_state=$(bb cat /sys/class/udc/dummy_udc.0/state)"
[ -s /run/marble-ssh/dropbear.pid ]
[ -f /sys/class/net/usb1/address ]
[ "$(bb cat /sys/class/udc/dummy_udc.0/state)" = configured ]
[ "$(bb cat /sys/class/net/usb0/address)" = 02:00:00:4d:00:02 ]
[ "$(bb cat /sys/class/net/usb1/address)" = 02:00:00:4d:00:01 ]
[ -c /dev/ttyACM0 ] && [ -c /dev/ttyGS0 ] ||exit 11
echo 'composite=pass|acm=1|ecm=1'
[ ! -e /run/marble-hardware ]
if bb grep -q ' /sysroot ' /proc/mounts;then exit 12;fi
if [ -s /run/marble-recovery-reason ];then
 echo "reason=$(bb cat /run/marble-recovery-reason)"
 for p in /dev/sda33 /dev/mapper/sailfish-root /dev/mapper/sailfish-home /dev/mapper/sailfish-previous;do
   if [ -b "$p" ];then echo "protected=$p|ro=$(bb blockdev --getro "$p")";fi
 done
fi
if [ -f /run/udhcpd.pid ];then
 pid=$(bb cat /run/udhcpd.pid)
 kill -0 "$pid"
 echo 'dhcp_server=live'
fi
echo "shell_pty=$(bb grep -c ' /dev/pts ' /proc/mounts||:)"
bb timeout -k 1 16 /lab/link-namespace usb1
