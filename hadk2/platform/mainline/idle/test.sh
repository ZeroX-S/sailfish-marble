#!/bin/sh
# Only the test-owned loopback interface is ever modified. All changes live
# inside a disposable network namespace. No activation of IMS or modem units.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
b=$(cat /proc/sys/kernel/random/boot_id)
[ "$b" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ] && [ "$(uname -r)" = 7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(findmnt -nro FSTYPE --target /run)" = tmpfs ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
bb=/usr/libexec/marble-official/busybox
live=/run/marble-ims-ipv6-policy
[ -d "$live" ] && [ ! -L "$live" ] && [ "$(stat -c %u:%g:%a "$live")" = 0:0:700 ]
echo "OLD_SHA  /usr/libexec/marble-official/ims/ims-ipv6-policy.sh
3641f2398a8312c023cadfff6226094842044fd01ff6b24fff8d8698edc21c80  /usr/sbin/ip"|"$bb" sha256sum -s -c -
observed(){
 cat /proc/sys/kernel/random/boot_id
 "$bb" timeout -k 1 3 systemctl show marble-ims-ipv6-policy.service marble-official-ims.service marble-halium-modem.service -p MainPID -p ActiveState -p NRestarts
 stat -c %d:%i "$live"
 sha256sum "$live/desired" "$live/current"
 ip -6 rule show |sha256sum
 ip -6 route show table all proto 242 |sha256sum
 pidof lipstick pulseaudio
}
state=$(observed)
base=$(mktemp -d /run/mbl-ims-wait.XXXXXXXX)
case "$base" in /run/mbl-ims-wait.????????) ;;*)exit 11;;esac
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 [ "$(observed)" = "$state" ] ||rc=21
 [ -d "$base" ] && [ "$(readlink -f "$base")" = "$base" ] ||exit 23
 rm -rf -- "$base"
 [ ! -e "$base" ] ||rc=22
 echo "cleanup=$rc|end=$(cat /proc/sys/kernel/random/boot_id)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 exit "$rc"
}
trap finish EXIT
trap 'exit 93' HUP INT TERM
cd "$base"
echo "boot=$b|run=${base##*/}"
cat > old <<'OLD_TEXT'
OLD_BODY
OLD_TEXT
cat > event <<'NEW_TEXT'
NEW_BODY
NEW_TEXT
echo "OLD_SHA  old
NEW_SHA  event" |sha256sum -c -
mkdir -m 700 data
host=$(readlink /proc/self/ns/net)
cat > trial <<'INNER'
#!/bin/sh
set -eu
umask 077
[ "$$" = 1 ] && [ "$(readlink /proc/self/ns/net)" != "$1" ] && [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
[ "$(ip -o link show|cut -d' ' -f2)" = lo: ]
[ "$(awk '/Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
mount --make-rprivate /
mount -t proc -o nosuid,nodev,noexec,ro proc /proc
[ "$(readlink /proc/1/ns/pid)" = "$(readlink /proc/self/ns/pid)" ]
[ "$(readlink /proc/self/ns/net)" != "$1" ]
live=/run/marble-ims-ipv6-policy
ios=$(stat -c %d:%i "$live")
mount --bind "$PWD/data" "$live"
[ "$(stat -c %d:%i "$live")" != "$ios" ] && [ "$(stat -c %d:%i "$live")" = "$(stat -c %d:%i data)" ]
echo 'isolated=1|cpu=0|original_interfaces=lo|mount=tmpfs'
ip link set lo name rmnet_data0
ip link set rmnet_data0 up
ip -6 addr add 2001:db8:50::1/128 dev rmnet_data0 nodad
dev=rmnet_data0
rule(){ ip -6 rule show pref 10001 |grep -c 'lookup 1001 proto 242' ||:; }
route(){ ip -6 route show table 1001 proto 242 2>/dev/null |grep -c '^default dev rmnet_data0' ||:; }
sample(){
 read -r now _ < /proc/uptime
 awk -v k="$1" -v t="$now" '{print "cost="k"|time="t"|self="$14+$15"|child="$16+$17}' "/proc/$worker/stat"
 awk '/^processes /{print "fork_total="$2}' /proc/stat
}
await_count(){
 i=0
 needed=1
 if [ "$1" = 0 ];then needed=0;fi
 while :;do
    kill -0 "$worker" ||{ tail -6 "$log";exit 33; }
    if [ "$(rule)" = "$1" ] && [ "$(route)" = "$needed" ] && cmp -s data/current data/desired;then
        sleep .09
        if [ "$(rule)" = "$1" ] && [ "$(route)" = "$needed" ];then break;fi
    fi
    # The original poller leaves its comparator stale until its next pass.
    # The event implementation checks the journal, rather than the scratch.
    if [ "$(rule)" = "$1" ] && [ "$(route)" = "$needed" ] && [ "$(find data -name 'owned-*' |wc -l)" = "$1" ];then
        sleep .09
        if [ "$(rule)" = "$1" ] && [ "$(route)" = "$needed" ];then break;fi
    fi
    i=$((i+1));[ "$i" -lt 44 ] ||{ echo "wait_failure=$2|count=$(rule)|route=$(route)";tail -6 "$log";exit 34; }
    sleep .05
 done
 echo "step=$2|rules=$1|wait_polls=$i"
}
for kind in old event;do
 log=$kind.log
 /bin/sh "$kind" > "$log" 2>&1 &
 worker=$!
 await_count 1 "$kind-start"
 sleep .25
 sample "$kind-start"
 sleep 12
 sample "$kind-end"
 kill -0 "$worker"
 [ "$(rule)" = 1 ] && [ "$(route)" = 1 ]
 if [ "$kind" = event ];then
   grep -Fxq 'marble_ims_events=ready|source=netlink|rescan_seconds=60' "$log"
   # Journal must not be rewritten by a time-based scan during quiet state.
   [ "$(wc -l < "$log")" = 1 ]
   ip -6 addr add 2001:db8:50::2/128 dev "$dev" nodad
   await_count 2 two-addresses
   ip -6 addr del 2001:db8:50::1/128 dev "$dev"
   await_count 1 removed-first
   sleep .15
   ip -6 rule show pref 10001 |grep -Fq 'from 2001:db8:50::2 lookup 1001 proto 242'
   ip link set "$dev" down
   await_count 0 link-down
   ip link set "$dev" up
   if ! ip -o -6 addr show dev "$dev"|grep -q '2001:db8:50::2/';then ip -6 addr add 2001:db8:50::2/128 dev "$dev" nodad;fi
   await_count 1 link-up
   ip -6 addr del 2001:db8:50::2/128 dev "$dev"
   await_count 0 no-address
   ip -6 addr add 2001:db8:50::3/128 dev "$dev" nodad
   await_count 1 different-address
   sleep .15
   ip -6 rule show pref 10001 |grep -Fq 'from 2001:db8:50::3 lookup 1001 proto 242'
   # No monitor wakeups should be necessary in the steady state. Compare
   # the active script, the monitor child and reaped children separately.
   child=$(cat "/proc/$worker/task/$worker/children")
   set -- $child
   [ "$#" = 1 ] && [ "$(cat "/proc/$1/comm")" = ip ]
   sample wait-begin
   first=$(awk '{print $14+$15}' "/proc/$1/stat")
   sleep 62
   sample wait-end
   last=$(awk '{print $14+$15}' "/proc/$1/stat")
   echo "monitor_ticks=$((last-first))"
   [ "$(wc -l < "$log")" = 1 ] && [ "$(rule)" = 1 ]
   # Force only this test monitor to exit. The stock policy must take over
   # in the same PID. Both service implementations see only namespace data.
   kill -TERM "$1"
   sleep 1.3
   kill -0 "$worker"
   grep -Fq 'marble_ims_events=fallback|reason=disconnected' "$log"
   [ "$(rule)" = 1 ] && [ "$(route)" = 1 ]
   ip -6 addr del 2001:db8:50::3/128 dev "$dev"
   await_count 0 reverted-poller
   echo 'fallback=restored|retained_policy=1|monitor_gone=1'
 fi
 kill -TERM "$worker"
 wait "$worker" ||exit 41
 /bin/sh old --cleanup
 [ "$(rule)" = 0 ] && [ "$(route)" = 0 ] && [ "$(find data -name 'owned-*'|wc -l)" = 0 ]
 echo "cleanup_policy=$kind|journal=empty|rule=0|route=0"
done
[ -z "$(find data -name 'events.*' -print -quit)" ]
[ -z "$(pidof ip ||:)" ]
echo 'policy_result=pass|radio_used=0|data_sessions_changed=0'
INNER
"$bb" timeout -k 4 119 taskset -c 0 nice -n 19 /usr/bin/unshare --net --pid --mount --ipc --fork --kill-child --propagation private /bin/sh trial "$host"
