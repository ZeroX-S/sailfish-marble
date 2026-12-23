#!/bin/sh
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
b=$(cat /proc/sys/kernel/random/boot_id)
[ "$b" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ] && [ "$(uname -r)" = 7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
bb=/usr/libexec/marble-official/busybox
[ "$(systemctl show marble-ims-ipv6-policy.service -p MainPID --value)" = 13640 ]
root=/run/marble-ims-ipv6-policy
fingerprint(){
    sha256sum "$root/current" "$root/desired"
    ip -o -6 rule show|sha256sum
    ip -6 route show table all proto 242|sha256sum
    pidof lipstick pulseaudio
    cut -d' ' -f22 /proc/13640/stat
}
old=$(fingerprint)
w=$(mktemp -d /run/mbl-ims-shadow.XXXXXXXX)
case "$w" in /run/mbl-ims-shadow.????????) ;;*)exit 2;;esac
child=
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 if [ -n "$child" ];then kill -TERM "$child" 2>/dev/null ||:;wait "$child" 2>/dev/null ||:;fi
 cd /
 rm -rf -- "$w"
 [ "$old" = "$(fingerprint)" ] && [ ! -e "$w" ] ||rc=65
 echo "cleanup=$rc|boot=$(cat /proc/sys/kernel/random/boot_id)|display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 exit "$rc"
}
trap finish EXIT
trap 'exit 67' HUP TERM INT
cd "$w"
cat > passive <<'READ_ONLY'
#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
grep -Eq '^Cap(Eff|Bnd):[[:space:]]+0+$' /proc/self/status
[ "$(grep -Ec '^Cap(Eff|Prm|Bnd):[[:space:]]+0+$' /proc/self/status)" = 3 ]
reconcile(){
    ip -o -6 addr show up scope global |awk '$2~/^rmnet_data[0-9]+$/&&$0!~/ (tentative|dadfailed)( |$)/{n++}END{print "snapshot="n+0}'
}
EVENT_OBSERVER
READ_ONLY
taskset -c 0 nice -n 19 /usr/sbin/capsh --drop=all --no-new-privs --shell=/bin/sh -- ./passive > observer 2>&1 &
child=$!
sleep 1
grep -Fq 'marble_ims_events=ready' observer ||{ head -5 observer;exit 68; }
set -- $(cat "/proc/$child/task/$child/children")
[ "$#" = 1 ] && [ "$(cat /proc/"$1"/comm)" = ip ] ||exit 69
monitor=$1
capture(){
 read -r up _ < /proc/uptime
 echo "sample=$1|at=$up|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 for n in 13640 "$child" "$monitor";do
  awk '{print "pid="$1"|start="$22"|current="$14+$15"|children="$16+$17}' "/proc/$n/stat"
 done
 awk '$1=="usage_usec"{print "legacy_service_us="$2}' /sys/fs/cgroup/system.slice/marble-ims-ipv6-policy.service/cpu.stat
}
echo "boot=$b|pid=$child|monitor=$monitor|policy=13640|read_only=1"
capture before
sleep 64
capture after
echo "callbacks=$(grep -c '^snapshot=' observer)|same_count=$(grep -c '^snapshot=1$' observer)"
kill -TERM "$child";wait "$child";child=
[ ! -e "/proc/$monitor" ]
