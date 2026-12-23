#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for n in 1445 13640 1659 8789 1583 12839 2801 463 12840 5874 1480 476 257 5768 1675 499;do
 [ -r /proc/$n/status ] ||continue
 g=$(cat /proc/$n/cgroup)
 case "$g" in 0::/system.slice/*|*lxc*|*marble*) :;;*) continue;;esac
 printf 'unit=%s|name=%s|pid=%s|exe=%s\n' "$g" "$(cat /proc/$n/comm)" "$n" "$(readlink /proc/$n/exe)"
 if [ "$(cat /proc/$n/comm)" = sh ];then
 tr '\000' '\n' < /proc/$n/cmdline |awk '/^\/usr\/libexec\/marble[-a-z0-9_./]+$|^\/usr\/bin\/marble[-a-z0-9_./]+$/{print "wrapper="$0;exit}'
 fi
done
awk '$1~/^(11|13|15|42|172|188|211|212|230|239|246|249):$/ {print $1,$NF}' /proc/interrupts
bb=/usr/libexec/marble-official/busybox
for d in /sys/fs/cgroup/system.slice/marble*.service /sys/fs/cgroup/system.slice/droid*.service;do
 [ -r "$d/cpu.stat" ] ||continue
 awk -v id="${d##*/}" '$1=="usage_usec" && $2>3000000{print "cpu_usec="id"|total="$2}' "$d/cpu.stat"
done
for f in /sys/kernel/tracing/events/sched/sched_process_fork/format /sys/kernel/debug/tracing/events/sched/sched_process_fork/format;do
 if [ -f "$f" ];then echo "tracing_available=$f";fi
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
