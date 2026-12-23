#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
for u in marble-ims-ipv6-policy marble-official-ims marble-halium-modem;do
 echo "service=$u"
 systemctl show "$u.service" -p ActiveState -p MainPID -p NRestarts -p PartOf -p BindsTo -p RequiredBy -p BoundBy -p PropagatesReloadTo -p Restart -p RestartUSec -p DropInPaths -p FragmentPath -p CanReload -p CanStop -p CanStart
done
d=/run/marble-ims-ipv6-policy
cmp "$d/current" "$d/desired"
for p in "$d"/owned-*;do
 [ -f "$p" ] ||continue
 read -r iface table pref address < "$p"
 n=$(ip -6 rule show pref "$pref" |awk -v x="$address" -v t="$table" '$2=="from"&&$3==x&&$4=="lookup"&&$5==t&&$6=="proto"&&$7==242{n++} END{print n+0}')
 o=$(ip -6 route show table "$table" proto 242|awk -v d="$iface" '$1=="default"&&$2=="dev"&&$3==d{n++}END{print n+0}')
 echo "managed_pair=kernel|matching_rules=$n|matching_routes=$o"
done
ip -o -6 addr show up scope global |awk '$2~/^rmnet_data[0-9]+$/&& $0!~/ (tentative|dadfailed)( |$)/{n++}END{print "eligible="n+0}'
ip -o -6 rule show|awk '/proto 242/{n++}END{print "owned="n+0}'
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] && echo 'display=off'
for f in /usr/lib/systemd/system/marble-ims-ipv6-policy.service.d/80-marble-events.conf /etc/systemd/system/marble-ims-ipv6-policy.service.d/80-marble-events.conf /usr/libexec/marble-power/ims-ipv6-events;do
 [ ! -e "$f" ] && [ ! -L "$f" ] ||echo "already_present=$f"
done
systemctl --failed --no-legend --no-pager |wc -l
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
