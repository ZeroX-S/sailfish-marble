# QEMU dummy-controller-only extension to /lab/watch. Disconnect and
# re-enumerate only inside this virtual guest, never apply to a real UDC.
[ "$(bb tr -d '\000' </proc/device-tree/compatible)" = linux,dummy-virt ]
bb grep -qw 'marble_rescue_lab=1' /proc/cmdline
[ "$(bb ls /sys/class/udc)" = dummy_udc.0 ]
[ -e /sys/module/dummy_hcd ]
[ ! -e /dev/kgsl-3d0 ]
f=/sys/class/udc/dummy_udc.0
ssh_pid=$(bb cat /run/marble-ssh/dropbear.pid)
lease_pid=$(bb cat /run/udhcpd.pid)
udc=/config/usb_gadget/marble_witness/UDC
[ "$(bb cat "$udc")" = dummy_udc.0 ]
for round in 1 2;do
 printf '\n' > "$udc"
 bb sleep 1
 echo "unplug=$round|state=$(bb cat "$f/state")"
 [ ! -e /sys/class/net/usb1 ]
 [ ! -e /dev/ttyACM0 ]
 [ -z "$(bb cat "$udc")" ]
 printf 'dummy_udc.0\n' > "$udc"
 for i in $(bb seq 1 75);do
  if [ -e /sys/class/net/usb1/address ] && [ -c /dev/ttyACM0 ];then break;fi
  bb sleep 0.1
 done
 [ "$(bb cat "$f/state")" = configured ]
 [ -e /sys/class/net/usb1/address ]
 echo "enumeration=$round|devnum=$(bb cat /sys/bus/usb/devices/1-1/devnum)"
 [ -c /dev/ttyACM0 ] && [ -c /dev/ttyGS0 ]
 [ "$ssh_pid" = "$(bb cat /run/marble-ssh/dropbear.pid)" ]
 [ "$lease_pid" = "$(bb cat /run/udhcpd.pid)" ]
 kill -0 "$ssh_pid";kill -0 "$lease_pid"
 bb rm -f /run/lease-check
 bb timeout -k 2 19 /lab/link-namespace usb1
 echo "replug=$round|acm=1|ecm=1|servers_unchanged=1"
done
