#!/bin/sh
# Count kernel timer functions, never export raw trace lines, addresses or task names.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$boot" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ] && [ "$(uname -r)" = 7.2.8 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
trc=/sys/kernel/debug/tracing
[ "$(findmnt -nro FSTYPE --target "$trc")" = tracefs ]
[ "$(stat -f -c %T /run)" = tmpfs ]
ev='timer/hrtimer_expire_entry timer/timer_expire_entry'
identity(){
 cat /proc/sys/kernel/random/boot_id
 cat "$trc/tracing_on" "$trc/current_tracer"
 for f in $ev;do cat "$trc/events/$f/enable";done
 for p in lipstick sensorfwd pulseaudio mce dsme-server;do pidof "$p"||return 1;done
 lxc-info -n android -pH
}
before=$(identity)
hold(){
 [ "$before" = "$(identity)" ] && [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] &&
 [ "$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)" = suspended ] &&
 [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
}
hold ||exit 30
w=$(mktemp -d /run/marble-idle.XXXXXXXX)
inst=$trc/instances/${w##*/}
made=0
cleanup(){
 rc=$?
 trap - EXIT HUP INT TERM
 if [ "$made" = 1 ];then
  echo 0 > "$inst/tracing_on" ||rc=61
  for f in $ev;do echo 0 > "$inst/events/$f/enable"||rc=62;done
  rmdir "$inst" ||rc=63
 fi
 rmdir "$w" ||rc=64
 hold ||rc=65
 echo "cleanup=$rc|end=$boot"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 70' HUP INT TERM
mkdir "$inst";made=1
echo 0 > "$inst/tracing_on"
echo 384 > "$inst/buffer_size_kb"
for f in $ev;do echo 1 > "$inst/events/$f/enable";done
: > "$inst/trace"
sample(){
 echo "point=$1|t=$(cut -d' ' -f1 /proc/uptime)|display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|suspend=$(cat /sys/power/suspend_stats/success)"
 cg=/sys/fs/cgroup
 # Keep only core Android and system counters. A leaf can disappear on a restart.
 awk '$1=="usage_usec"{s=FILENAME;sub(/^\/sys\/fs\/cgroup\//,"",s);sub(/\/cpu.stat$/,"",s);print "cost="s"|us="$2}' "$cg"/cpu.stat "$cg"/init.scope/cpu.stat "$cg"/system.slice/cpu.stat "$cg"/user.slice/cpu.stat "$cg"/lxc.payload.android/cpu.stat "$cg"/lxc.payload.android/uid_1000/cpu.stat ||exit 31
 awk '/^cpu /{print "times="$2" "$3" "$4" "$5" "$6" "$7" "$8} $1=="ctxt"||$1=="processes"{print $1"="$2}' /proc/stat
 awk '$NF=="arch_timer"||$NF=="apps_rsc"||$NF=="arch_mem_timer" {n=0;for(i=2;i<=9;i++)n+=$i;print "irq="$NF"|n="n}' /proc/interrupts
 awk '{print "task="$1"|start="$22"|self="$14+$15"|children="$16+$17}' /proc/1/stat /proc/1445/stat /proc/1480/stat
}
echo "run=${w##*/}|boot=$boot"
sample start
echo 1 > "$inst/tracing_on"
sleep 14
echo 0 > "$inst/tracing_on"
sample finish
hold ||exit 33
taskset -c 0 nice -n 19 awk '
/^[^#].*timer_expire_entry: / {
  n++;for(i=1;i<=NF;i++)if($i~/^function=[a-zA-Z_][a-zA-Z0-9_]*([.][a-zA-Z0-9_]+)*$/){seen[$i]++;matched++}
}
END{for(x in seen)print x"|count="seen[x];print "events="n"|resolved="matched;exit(n==0||n!=matched)}' "$inst/trace"
awk -F: '/^(overrun|commit overrun|dropped events):/{n+=$2}END{print "trace_loss="n+0;exit(n!=0)}' "$inst"/per_cpu/cpu*/stats
