#!/bin/sh
# Count only the identified adaptation supervisors' own immediate forks.
# No command lines, filenames, network addresses, user tasks or GPU buffers.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
boot=$(cat /proc/sys/kernel/random/boot_id)
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
[ "$(uname -r)" = 7.2.8 ] && [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
t=/sys/kernel/debug/tracing
[ "$(findmnt -nro FSTYPE --target "$t")" = tracefs ]
peers='13640 1659 8789 1583 12839 2801 12840 1675 1445'
state(){
  cat /proc/sys/kernel/random/boot_id
  for p in $peers; do awk '{print $1":"$22}' "/proc/$p/stat";done
  cat "$t/tracing_on" "$t/current_tracer" "$t/events/sched/sched_process_fork/enable"
}
pids=$(state)
[ "$(lxc-info -n android -pH)" = 1445 ]
for p in $peers;do
 case "$(cat "/proc/$p/cgroup")" in 0::/system.slice/marble-*.service|0::/lxc.payload.android) ;;*)exit 11;;esac
done
[ "$(stat -f -c %T /run)" = tmpfs ]
d=$(mktemp -d /run/marble-idle.XXXXXXXX)
name=${d##*/}
inst=$t/instances/$name
event=$inst/events/sched/sched_process_fork
cleanup(){
 rc=$?
 trap - EXIT HUP TERM INT
 if [ -d "$inst" ];then
   echo 0 > "$inst/tracing_on" ||rc=61
   echo 0 > "$event/enable" ||rc=61
   rmdir "$inst" ||rc=62
 fi
 rmdir "$d" ||rc=63
 [ "$pids" = "$(state)" ] ||rc=64
 echo "cleanup=$rc|end=$(cat /proc/sys/kernel/random/boot_id)"
 exit "$rc"
}
[ ! -e "$inst" ]
mkdir "$inst" ||{ rmdir "$d";exit 13; }
trap cleanup EXIT
trap 'exit 90' HUP TERM INT
echo 0 > "$inst/tracing_on"
echo 64 > "$inst/buffer_size_kb"
expr=
for p in $peers;do
 [ -z "$expr" ] || expr="$expr || "
 expr="${expr}parent_pid == $p"
done
echo "$expr" > "$event/filter"
grep -Fq 'parent_pid == 13640' "$event/filter"
echo 1 > "$event/enable"
echo "boot=$boot|run=$name|monitored=$peers"
snapshot(){
 awk '/^(intr |ctxt |processes )/{print $1"="$2}' /proc/stat
 awk '{print "uptime="$1}' /proc/uptime
 echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 for s in marble-ims-ipv6-policy marble-halium-modem marble-halium-camera marble-halium-vibrator marble-official-ims marble-fp-hal marble-official-gnss marble-halium-wlan-station;do
  awk -v s="$s" '$1=="usage_usec"{print "cost="s"|us="$2}' "/sys/fs/cgroup/system.slice/$s.service/cpu.stat"
 done
}
snapshot
echo 1 > "$inst/tracing_on"
sleep 20
echo 0 > "$inst/tracing_on"
snapshot
awk '/sched_process_fork:/{for(i=1;i<=NF;i++) if($i~/^pid=/){split($i,p,"=");children[p[2]]++;total++}} END{for(k in children)print "parent="k"|immediate_forks="children[k];print "sample_total="total+0}' "$inst/trace"
awk '/^overrun:|^dropped events:|^commit overrun:/{loss+=$NF} END{print "lost="loss+0;exit(loss!=0)}' "$inst"/per_cpu/cpu*/stats
