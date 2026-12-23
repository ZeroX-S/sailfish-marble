#!/bin/sh
# The only network changes occur inside a new private netns. No SSH or user
# network configuration is given to the test. Remove only idle modules that
# were absent at entry and were loaded in the test.
set -eu
umask 077
ulimit -c 0
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
mode=TRIAL_MODE
case "$mode" in inspect|stack) ;;*)exit 10;;esac
bb=/usr/libexec/marble-official/busybox
[ "$(uname -r)" = 7.2.8 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(rpm -q --qf '%{SHA1HEADER}' connman-plugin-vpn-wireguard)" = 5f90df3319fcdee235d5ef0a9a6389f894744817 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(findmnt -rn -o FSTYPE --mountpoint /run)" = tmpfs ] && [ "$(cat /sys/class/net/wlan0/carrier)" = 1 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ] && [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2500000 ]
[ "$(busctl --system --no-pager --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_call_state)" = 'ss "none" "normal"' ]
rpm -V --noscripts connman connman-configs-sailfish connman-plugin-vpn-wireguard
echo "INPUT_HASH  $PROBE"|sha256sum -c -
sha256sum -c - <<'PINS'
5e1a6fbfe87de5238b5177e6ebedd0c2705aec52e9a0ff0359d7cb195c91ab61  /usr/sbin/connman-vpnd
0c8ac53c95c6ecd7fcda31af62823c8f668f386185671b11d04821eb95dd9dcc  /usr/lib64/connman/plugins-vpn/wireguard.so
b29399c28159f07255922a608e684c693e188a028723a00edadd8df5c587ed0d  /etc/connman/vpn-dbus-access.conf
0fb0e323b23352c0716d713b231964d41f1e99b3466bd2fa9a01ea8220012d59  /etc/connman/connman-vpn.conf
07b4bd8377c0f214bd7e314b860cd31159b0ed5c9edd40c1df08c2db5654faaa  /usr/share/dbus-1/system.d/connman-vpn-dbus.conf
6bfb03d6333117e5beac7f006cc9f689bc0c15cd213399711a5a8366d3fb2cc0  /etc/connman/main.conf
a7e1beb47cd4a6775204ef710b8241d7793d91f38c0f96656c04b2f3df4e9d26  /usr/libexec/marble-official/busybox
PINS
drivers='wireguard ip6_udp_tunnel udp_tunnel libchacha20poly1305 libpoly1305 libcurve25519 libchacha'
[ "$mode" != stack ] ||drivers="veth $drivers 8021q garp mrp stp llc"
for name in $drivers;do [ ! -d "/sys/module/$name" ] ||exit 11;done
for item in /run/mbl-net.*;do [ ! -e "$item" ] && [ ! -L "$item" ] ||exit 12;done
baseline(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|taint=$(cat /proc/sys/kernel/tainted)|wifi=$(cat /sys/class/net/wlan0/carrier)|bl=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 for p in 311 5874 5878 13639 14607 335 14539 28900;do
  awk '{print "owner="$1"|start="$22}' "/proc/$p/stat"||return 1
 done
 for n in connman connman-vpn ofono mce bluetooth sshd.socket;do
  systemctl is-active --quiet "$n" ||return 1
 done
 [ "$(pidof connman-vpnd):$(pidof connmand):$(pidof lipstick)" = 5878:5874:14607 ] ||return 1
 echo "route4=$(ip -4 route show default |sha256sum|cut -c1-64)|rules=$(ip -4 rule show|sha256sum|cut -c1-64)"
 echo "route6=$(ip -6 route show default |sed -E 's/ expires [0-9]+sec//g' |sha256sum|cut -c1-64)|rules=$(ip -6 rule show |sha256sum|cut -c1-64)"
 echo "links=$(ls -1 /sys/class/net|sha256sum|cut -c1-64)|resolver=$(sha256sum /etc/resolv.conf |cut -c1-64)"
 echo "failed=$(systemctl --no-legend --failed|wc -l)"
}
modset(){ awk '{print $1}' /proc/modules|sort|sha256sum|cut -c1-64; }
modules=$(modset)
echo "module_set=$modules|loaded=$(wc -l </proc/modules)"
[ "$(pidof systemd-resolved)" = 311 ]
init=$(baseline)
echo "$init"
dir=$(mktemp -d /run/mbl-net.XXXXXXXX)
case "$dir" in /run/mbl-net.????????) ;;*)exit 18;;esac
cd "$dir"
armed=0
cleanup(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 if [ "$armed" = 1 ];then
  for name in $drivers;do
   [ -d "/sys/module/$name" ] ||continue
   # A network namespace is torn down asynchronously by the kernel.
   for i in 1 2 3 4 5 6 7 8;do
    [ "$(cat "/sys/module/$name/refcnt")" != 0 ] ||break
    sleep .20
   done
   if [ "$(cat "/sys/module/$name/refcnt")" = 0 ] && [ -z "$(ls "/sys/module/$name/holders")" ];then
    "$bb" timeout -k 1 3 rmmod "$name" && echo "released=$name" ||rc=86
   else echo "still_active=$name";rc=87;fi
  done
 fi
 if [ -e "$dir/r/usr/bin" ] ||grep -Fq "$dir/" /proc/self/mountinfo;then
  echo 'unexpected_mount=1';rc=88
 else
  rm -rf -- "$dir" ||rc=89
 fi
 [ ! -e "$dir" ] ||rc=89
 result=$(baseline)||rc=90
 echo "$result"
 [ "$result" = "$init" ] ||rc=91
 [ "$(modset)" = "$modules" ] ||rc=92
 echo "module_set=$(modset)|loaded=$(wc -l </proc/modules)"
 echo "cleanup=$rc|mode=$mode|end=$(cat /proc/sys/kernel/random/boot_id)"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 70' TERM HUP INT
tar -xf "$PROBE"
sha256sum -c hashes
sha256sum -c module.list
sha256sum -c - <<'DRIVERS'
3ff0dfa7f56bfaa4603cf5c5b92dfad57e9fc430f65de739bdb07467419fd914  /usr/lib/systemd/systemd-resolved
b20cfd5f3de6a4f65b184a04e5dce4525075eeb609b1806ce8bde5d0f55cdb09  /usr/share/dbus-1/system.d/org.freedesktop.resolve1.conf
e20726ffd1e82c7ba7ac0849588bdd653591474b08d21ad68b0e7fe21d595cb3  /lib/modules/7.2.8/kernel/net/802/garp.ko
bbaf6cb9101e9040932985c584a801d46d28cb768691f0e54586ff42fe976abe  /lib/modules/7.2.8/kernel/net/802/mrp.ko
b49cbcf75f2076450974aacce75890b07be35ed9bc1fd8a4f7c463b8c3b9a73a  /lib/modules/7.2.8/kernel/net/802/stp.ko
76febc55d333499aac3c8863b23f07ba8da090fbe18d86d461bda4bc6f4a604b  /lib/modules/7.2.8/kernel/net/8021q/8021q.ko
7a9cd8d1ce641edf7f630acd5ecd5eacfb7cd35e5ce9e10b67000dabe1268200  /lib/modules/7.2.8/kernel/net/llc/llc.ko
DRIVERS
rpm -K --nosignature tools.rpm
[ "$(rpm -qp --qf '%{NEVRA}' tools.rpm)" = wireguard-tools-1.0.20210914+git1-1.1.4.jolla.aarch64 ]
mkdir package
rpm2cpio tools.rpm >input.cpio
(cd package; "$bb" cpio -idm <../input.cpio)
[ -f package/usr/bin/wg ] && [ ! -L package/usr/bin/wg ] ||exit 21
cp package/usr/bin/wg client
echo "f8574d5ca5f099e36b3589048cc58554786d6e7a78b57a8c6c5e59558a2b9ac6  client"|sha256sum -c -
echo "run=${dir##*/}|mode=$mode|payload=INPUT_HASH"
net=$(readlink /proc/self/ns/net)
if [ "$mode" != inspect ];then
 [ "$modules" = 35c3960da6e1d6654d2941057b7691299f126a4f879466fc73f5cad3301f61ed ]
 [ "$(modset)" = "$modules" ]
 armed=1
fi
"$bb" timeout -k 3 65 taskset -c 0 nice -n 19 unshare --net --ipc --uts --mount --pid --fork --kill-child --propagation private /bin/sh isolate "$mode" "$net"
[ "$init" = "$(baseline)" ] ||exit 23
