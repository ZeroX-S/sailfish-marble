#!/bin/busybox sh
set -eu
export PATH=/bin:/sbin:/usr/bin:/usr/sbin HOME=/root
bb(){ /bin/busybox "$@"; }
[ "$(bb tr -d '\000' </proc/device-tree/compatible)" = linux,dummy-virt ]
bb ip link set lo up
bb ip link set usb1 up
# Query netlink in the host namespace. The inherited sysfs mount still
# belongs to the device side of the virtual cable.
tries=0
until bb ip -o link show dev usb1 | bb grep -qw LOWER_UP;do
 tries=$((tries+1))
 if [ "$tries" -ge 30 ];then
  bb ip link show dev usb1
  echo 'host_carrier=timeout'
  exit 23
 fi
 bb sleep 0.1
done
echo "host_carrier=ready|polls=$tries"
bb udhcpc -i usb1 -n -q -t 7 -T 1 -s /lab/lease || {
 bb ip link show dev usb1
 exit 22
}
bb grep -Fx 'dhcp_lease=192.168.231.2|interface=usb1' /run/lease-check
bb ip route get 192.168.231.1 |bb grep -F 'dev usb1'
bb ping -I usb1 -c 2 -W 1 192.168.231.1 >/dev/null
echo 'usb_data=pass|echo_replies=2'
/bin/dropbearmulti dropbearkey -y -f /run/marble-ssh/host-key |bb awk '/^ssh-ed25519 /{print "192.168.231.1 " $1,$2;print "[192.168.231.1]:2222 " $1,$2}' >/root/.ssh/known_hosts
[ -s /root/.ssh/known_hosts ]
client(){
 /lab/client -o BatchMode=yes -o StrictHostKeyChecking=yes -i /lab/test-id -p 2222 "$@"
}
value=$(client -T root@192.168.231.1 'cat /proc/sys/kernel/random/boot_id' </dev/null)
[ "$value" = "$(bb cat /proc/sys/kernel/random/boot_id)" ]
echo 'guest_query=pass|boot_match=1'
reply=$(client -t root@192.168.231.1 'test -t 0 && echo rescue_pty=pass' </dev/ttyAMA0)
[ "$(printf '%s' "$reply" |bb tr -d '\r')" = rescue_pty=pass ]
echo rescue_pty=pass
echo 'controlled_host=pass'
