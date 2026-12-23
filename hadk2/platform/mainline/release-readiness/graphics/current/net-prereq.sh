#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
echo boot=$(cat /proc/sys/kernel/random/boot_id)
ip -V
type ip
command -v /usr/sbin/ip ||:
ls -l "$(command -v ip)"
rpm -qf "$(readlink -f "$(command -v ip)")"
sha256sum "$(readlink -f "$(command -v ip)")"
cat /proc/sys/net/ipv6/conf/default/disable_ipv6
[ -d /sys/module/dummy ] && echo dummy=available ||echo dummy=absent
[ -d /sys/module/veth ] && echo veth=available ||echo veth=absent
echo "lo_owners=$(awk 'END{print NR-1}' /proc/net/netlink)"
r=/run/marble-ims-ipv6-policy
echo "runtime=$(stat -c %u:%g:%a "$r")"
for f in "$r"/*;do
 [ -f "$f" ] && [ ! -L "$f" ] ||exit 42
 k=${f##*/}
 case "$k" in owned-*) k=owned;;addresses|current|desired|routes|rules) :;;*)k=unknown;;esac
 echo "policy_file=$k|mode=$(stat -c %u:%g:%a "$f")"
done
cat /sys/class/backlight/ae94000.dsi.0/bl_power
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 5 /usr/bin/unshare --net --mount --propagation private --fork --kill-child sh -ec '
  [ "$(readlink /proc/self/ns/net)" != "$(readlink /proc/1/ns/net)" ]
  [ "$(ip -o link show | cut -d" " -f2)" = lo: ]
  echo network=private
  ip link show lo|head -1
  ip -6 rule show
  ip link set lo name rmnet_data0
  ip link set rmnet_data0 up
  ip -6 addr add 2001:db8:1234::1/128 dev rmnet_data0 nodad
  ip -o -6 addr show up scope global
  ip -6 route replace table 1001 default dev rmnet_data0 metric 256 proto 242
  ip -6 rule add pref 10001 from 2001:db8:1234::1/128 table 1001 protocol 242
  ip -6 rule show pref 10001
  ip -6 -d rule show pref 10001
  ip -6 route show table 1001
  ip -6 -o monitor address link > /dev/null &
  monitor=$!
  sleep .25
  kill -0 "$monitor"
  awk -v id="$monitor" "\$3==id{print \$2,\$4}" /proc/net/netlink
  kill "$monitor"
  wait "$monitor" ||:
  ip -6 rule del pref 10001 from 2001:db8:1234::1/128 table 1001 protocol 242
  ip -6 route flush table 1001 proto 242
  /usr/bin/busybox --list |grep -E "^(timeout|ip|ash|sleep|sh|cmp|mkfifo)$"
'
echo end=$(cat /proc/sys/kernel/random/boot_id)
