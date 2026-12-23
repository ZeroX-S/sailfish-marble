#!/bin/sh
# Existing kernel dependencies and service switches. No autoload or user configuration.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
bb=/usr/libexec/marble-official/busybox
"$bb" --list |grep -E '^(nslookup|dnsd|udhcpc|ip|httpd|nc|ping|ping6|ifconfig|chroot|netstat|logger|mkfifo|base64)$'
for p in modinfo modprobe nsenter unshare ping ping6 curl ip systemd-resolve getent resolvectl python3 dbus-daemon dbus-send dbus-monitor; do command -v "$p"||:; done
for p in /usr/sbin/connman-vpnd /usr/sbin/connmand;do
 echo "binary=$p"
 "$bb" timeout -k 1 3 "$p" --help 2>&1|head -42
done
for f in /usr/lib/systemd/system/connman-vpn.service /usr/lib/systemd/system/connman.service;do
 echo "unit=$f"
 grep -E '^(Type|User|Group|ExecStart|BusName|After|Requires|CapabilityBoundingSet|RuntimeDirectory)=' "$f"
done
awk '$1~/\/(wireguard|veth|dummy|tun)[.]ko:/{print}' /lib/modules/7.2.8/modules.dep
ls -l /usr/bin/nsenter /sbin/modprobe ||:
echo "loaded=$(wc -l </proc/modules)|older=$(cat /proc/sys/kernel/tainted)|module_start=$(cat /proc/sys/kernel/modules_disabled)"
for e in /usr/sbin/connman-vpnd /usr/lib64/connman/plugins-vpn/wireguard.so;do
 "$bb" strings "$e"|grep -E '^/[a-zA-Z0-9_./-]*(vpn|connman)[a-zA-Z0-9._/-]*$|^net[.]connman.*(vpn|VPN)|^(WireGuard[.]|wg[0-9%_]|.*[.]conf$)' |head -42
done
for f in /var/lib/connman /var/lib/connman-vpn /var/run/connman /run/connman;do [ ! -d "$f" ] || echo "layout=$f|directory=1";done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
