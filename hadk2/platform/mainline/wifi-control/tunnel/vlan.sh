#!/bin/sh
# Read-only attribution. Clean up only the exact first test's five autoloads,
# in reverse order after checking no other driver or VLAN is using them.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
action=review
boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$boot" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ] && [ "$(uname -r)" = 7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$boot|action=$action|total=$(wc -l </proc/modules)"
sha256sum -c - <<'PINS'
e20726ffd1e82c7ba7ac0849588bdd653591474b08d21ad68b0e7fe21d595cb3  /lib/modules/7.2.8/kernel/net/802/garp.ko
bbaf6cb9101e9040932985c584a801d46d28cb768691f0e54586ff42fe976abe  /lib/modules/7.2.8/kernel/net/802/mrp.ko
b49cbcf75f2076450974aacce75890b07be35ed9bc1fd8a4f7c463b8c3b9a73a  /lib/modules/7.2.8/kernel/net/802/stp.ko
76febc55d333499aac3c8863b23f07ba8da090fbe18d86d461bda4bc6f4a604b  /lib/modules/7.2.8/kernel/net/8021q/8021q.ko
7a9cd8d1ce641edf7f630acd5ecd5eacfb7cd35e5ce9e10b67000dabe1268200  /lib/modules/7.2.8/kernel/net/llc/llc.ko
PINS
for k in 8021q garp mrp stp llc;do
 [ "$(stat -c %Y /sys/module/"$k"/uevent)" = 1797756709 ]
 echo "triggered=$k|refs=$(cat /sys/module/"$k"/refcnt)|holders=$(ls /sys/module/"$k"/holders|sort|tr '\n' ',')"
done
[ "$(cat /sys/class/net/wlan0/carrier)" = 1 ] && [ "$(pidof connmand):$(pidof connman-vpnd)" = '5874:5878' ]
[ -z "$(ip -o link show type vlan)" ] && [ ! -e /sys/module/veth ] && [ ! -e /sys/module/wireguard ]
echo "vlan=0|links=$(ls -1 /sys/class/net|sha256sum|cut -c1-64)"
if [ "$action" = release ];then
 [ "$(wc -l </proc/modules)" = 143 ]
 [ "$(ls -1 /sys/class/net|sha256sum|cut -c1-64)" = 4654cc3af97701e0dd1baf5a8b79b230992bc27ebd1e6f741f7c76ad60c11f57 ]
 for k in 8021q garp mrp stp llc;do
  [ "$(cat /sys/module/"$k"/refcnt)" = 0 ] && [ -z "$(ls /sys/module/"$k"/holders)" ] ||exit 33
  /usr/libexec/marble-official/busybox timeout -k 1 3 rmmod "$k"
  echo "released=$k"
 done
 [ "$(wc -l </proc/modules)" = 138 ]
fi
echo "end=$(cat /proc/sys/kernel/random/boot_id)|total=$(wc -l </proc/modules)|wifi=$(cat /sys/class/net/wlan0/carrier)"
