#!/bin/busybox sh
set -eu
[ "$interface" = usb1 ]
case "$1" in
 bound|renew)
  [ "$ip" = 192.168.231.2 ]
  /bin/busybox ip addr replace "$ip/24" dev usb1
  echo "dhcp_lease=$ip|interface=$interface" > /run/lease-check;;
esac
