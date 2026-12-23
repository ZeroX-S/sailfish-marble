#!/bin/sh
# No loading. Check the installed driver and exact versions and dependencies.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
[ "$(uname -r)" = 7.2.8 ]
bb=/usr/libexec/marble-official/busybox
for n in wireguard libchacha libcurve25519 libpoly1305 libchacha20poly1305 udp_tunnel ip6_udp_tunnel veth dummy;do
 f=$(modinfo -F filename "$n")
 [ -f "$f" ] && [ ! -L "$f" ]
 echo "driver=$n|sha=$(sha256sum "$f"|cut -c1-64)|loaded=$([ -d "/sys/module/$n" ] && echo 1||echo 0)|ver=$(modinfo -F vermagic "$n")|depends=$(modinfo -F depends "$n")"
done
modprobe --show-depends wireguard
echo "kernel_modules_held=$(awk '$1=="wireguard"{print $3}' /proc/modules)"
echo "boot_taint=$(cat /proc/sys/kernel/tainted)"
for x in /etc/connman/*.conf /usr/share/dbus-1/system.d/connman-vpn-dbus.conf /usr/lib/systemd/system/connman-vpn.service;do
 [ ! -f "$x" ] ||rpm -qf --qf "managed=$x|%{NEVRA}\n" "$x"||:
done
"$bb" dnsd --help 2>&1|head -16
"$bb" nslookup --help 2>&1|head -11
"$bb" httpd --help 2>&1|head -14
[ "$(cat /sys/class/net/wlan0/carrier)" = 1 ]
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
