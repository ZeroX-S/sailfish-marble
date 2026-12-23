#!/bin/sh
# Focused pre/post checks of the 7.2.8 phone outside the private lab.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=7.2.8|os=5.3.0.26"
for pid in 311 5874 5878 13639 14607 335 14539 28900 3534 4698;do
 awk '{print "owner="$1"|start="$22}' /proc/"$pid"/stat
done
rpm -V --noscripts connman connman-plugin-vpn-wireguard connman-configs-sailfish adaptation-marble-halium-bluetooth adaptation-marble-mce-display
for k in /run/mbl-net.* /run/marble-alscc.* /run/mbl-bt.* /run/marble-wave11e-probe.* /usr/lib64/connman/plugins /etc/connman/main.conf.d/95-marble-vpn.conf /usr/bin/wg;do
 [ ! -e "$k" ] && [ ! -L "$k" ] ||exit 57
done
for n in adaptation-marble-connman-vpn wireguard-tools;do if rpm -q "$n" >/dev/null 2>&1;then exit 58;fi;done
echo "module_set=$(awk '{print $1}' /proc/modules|sort|sha256sum|cut -c1-64)|loaded=$(wc -l </proc/modules)"
echo "route4=$(ip -4 route show default|sha256sum|cut -c1-64)|rules=$(ip -4 rule show|sha256sum|cut -c1-64)"
echo "route6=$(ip -6 route show default|sed -E 's/ expires [0-9]+sec//g' |sha256sum|cut -c1-64)|rules=$(ip -6 rule show|sha256sum|cut -c1-64)"
echo "links=$(ls -1 /sys/class/net|sha256sum|cut -c1-64)|resolver=$(sha256sum /etc/resolv.conf|cut -c1-64)"
echo "headers=$(rpm -qa|wc -l)|digest=$(rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum|cut -c1-64)"
for n in connman connman-vpn systemd-resolved ofono sshd.socket bluetooth sensorfwd mce;do
 systemctl is-active --quiet "$n" ||exit 59
done
for what in Powered Pairable Discoverable Discovering;do
 echo "bluez=$what|$(busctl --system --no-pager --timeout=2 --auto-start=no get-property org.bluez /org/bluez/hci0 org.bluez.Adapter1 "$what")"
done
echo "wifi=$(cat /sys/class/net/wlan0/carrier)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|taint=$(cat /proc/sys/kernel/tainted)|failed=$(systemctl --no-legend --failed |wc -l)"
echo "remaining=0|production_vpn_package=absent|end=$(cat /proc/sys/kernel/random/boot_id)"
