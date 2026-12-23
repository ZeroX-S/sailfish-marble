#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
for d in /sys/kernel/tracing /sys/kernel/debug/tracing;do
 if [ -f "$d/available_events" ];then
  echo "trace_mount=$(findmnt -n -o TARGET,FSTYPE --target "$d")"
  grep -Ei '^(adreno|kgsl):.*(ctx|irq|submit|pwr|switch|issue|timestamp|fault|retire|hang|ring)' "$d/available_events" |head -90
  [ ! -d "$d/instances" ] || echo 'has_instance_support=1'
  break
 fi
done
for path in /sys/class/kgsl/kgsl-3d0 /sys/kernel/debug/kgsl/kgsl-3d0 /sys/kernel/debug/kgsl;do
 [ -d "$path" ] ||continue
 echo "dir=$path";ls -1 "$path"|grep -Ei 'ctx|ring|busy|power|state|preempt|fault|gpu|fw|model|timestamp|version|clock' |head -32 || :
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
