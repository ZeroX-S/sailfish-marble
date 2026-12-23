#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for g in vpn inet net_admin privileged netdev messagebus;do
 x=$(getent group "$g"|cut -d: -f3)
 echo "role=$g|gid=${x:-not_found}"
done
for pid in 5878 5874;do
 echo "daemon=$pid|name=$(cat /proc/$pid/comm)"
 grep -E '^(Uid|Gid|CapEff|CapBnd|NoNewPrivs):' /proc/"$pid"/status
 awk '$2~/x/&&$6~/plugins-vpn|libdbusaccess|libmnl|libcap[.]so/{print "module="$6}' /proc/"$pid"/maps|sort -u|head -22
done
for d in /usr/lib64/connman/plugins-vpn /usr/lib64/connman/plugins;do
 [ -d "$d" ]||continue
 echo "directory=$d"
 ls "$d"|head -25
done
for name in /run/dbus/system_bus_socket /var/run /lib /lib64 /usr/lib64 /etc/resolv.conf;do
 echo "system=$name|real=$(readlink -f "$name")"
done
rpm -ql connman |grep -E "dbus.*conf$" ||:
sha256sum /etc/connman/main.conf /usr/libexec/marble-official/busybox
for f in /usr/lib64/connman/plugins-vpn/wireguard.so /usr/sbin/connman-vpnd;do
 ldd "$f"|awk '{print $1}' |head -28
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
