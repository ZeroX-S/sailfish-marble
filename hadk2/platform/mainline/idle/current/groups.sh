#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for p in 1445 1480 1486 335 328 28900 14607 13640 1659 1675 2801 8789 12839 12840;do
 [ -f /proc/"$p"/stat ]||continue
 echo "process=$p|group=$(cut -c1-130 /proc/"$p"/cgroup)|schedstat=$([ -r /proc/"$p"/schedstat ] && echo yes || echo no)"
done
for n in /sys/fs/cgroup/*/cpu.stat;do
 name=$(basename "$(dirname "$n")")
 case "$name" in *.slice|lxc.*|system*|kernel*|init.scope)
 echo "sysgroup=$name|usage=$(head -1 "$n")";;
 esac
done
for name in timer/hrtimer_expire_entry timer/timer_expire_entry power/cpu_idle sched/sched_process_fork sched/sched_waking irq/irq_handler_entry;do
 t=/sys/kernel/debug/tracing/events/$name
 if [ -f "$t/format" ];then
   echo "type=$name"
   grep 'print fmt:' "$t/format"|cut -c1-190
 fi
done
for f in /sys/kernel/debug/tracing/tracing_on /sys/kernel/debug/tracing/current_tracer;do [ ! -f "$f" ]||head -1 "$f";done
for name in hrtimer_wakeup tick_sched_timer;do
 grep -E " [Tt] $name$" /proc/kallsyms |awk '{print "clock=" $3}' ||:
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
