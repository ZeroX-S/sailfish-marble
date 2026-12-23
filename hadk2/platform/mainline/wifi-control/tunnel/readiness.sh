#!/bin/sh
# Only package, driver and process facts. No actual VPN profile, key or destination.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|board=marble|os=5.3.0.26|kernel=$(uname -r)"
rpm -q --qf 'pkg=%{NEVRA}|%{SHA1HEADER}\n' connman connman-plugin-vpn-wireguard adaptation-marble-native-aw88263s iproute
rpm -V --noscripts connman connman-plugin-vpn-wireguard
rpm -ql connman-plugin-vpn-wireguard|head -15
rpm -ql connman|grep -E '(vpn|connman(d|ctl)$)'|head -23
rpm -qa --qf '%{NAME}\n'|grep -Ei '(vpn|wireguard|resolv|dnsmasq|libsodium|nacl|^libmnl)'|sort
for exe in ip wg wg-quick nsenter unshare runuser gdbus busctl connman-vpnd vpnctl connmanctl openssl getent drill dig nslookup dnsmasq;do command -v "$exe" ||:;done
for name in wireguard tun veth dummy;do
 m=/sys/module/$name
 if [ -e "$m" ];then echo "loaded=$name|refs=$(cat "$m/refcnt" ||:)";else echo "inactive=$name";fi
 find /lib/modules/7.2.8 -name "$name.ko*" -print|head -2
done
if [ -r /proc/config.gz ];then
 /usr/libexec/marble-official/busybox zcat /proc/config.gz|grep -E '^(# )?CONFIG_(WIREGUARD|TUN|VETH|DUMMY|IPV6|NET_NS|CRYPTO_CURVE25519|NET_UDP_TUNNEL|CRYPTO_LIB_CURVE25519|CRYPTO_LIB_CHACHA20POLY1305)( |=)'
fi
for f in /sys/class/net/wlan0/carrier /sys/class/backlight/ae94000.dsi.0/bl_power /sys/class/power_supply/qcom-battmgr-bat/temp;do echo "value=$(basename "$f")|$(cat "$f")";done
for unit in connman connman-vpn ofono sshd.socket;do echo "unit=$unit|$(systemctl show "$unit" -p MainPID -p ActiveState -p LoadState -p NRestarts|tr '\n' '|')";done
for n in /usr/sbin/connman-vpnd /usr/lib64/connman/plugins-vpn/wireguard.so /usr/lib64/connman/plugins/wireguard.so;do
 [ -f "$n" ] ||continue
 sha256sum "$n"
 /usr/libexec/marble-official/busybox strings "$n" |grep -E '^WireGuard[.]|^/usr/.*/wg$|^wg$|^wireguard[.]|^wireguard$'|head -36
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
