#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
for d in /run/marble*h*session*;do
 [ -e "$d/proof" ] || continue
 echo "$d"
 grep -E 'boot|ready|render|verified|pid|api|mode' "$d/proof" |grep -viE 'serial|address|path|token' |cut -b1-191 |head -18
 for f in egl gralloc hwc2;do
  echo "probe=$f"
  grep -Ei 'marble_|Adreno|readback|^[A-Z]+_(VENDOR|VERSION|RENDERER)|egl (error|fail)|not found' "$d/$f.log" |head -18|cut -b1-245
 done
 grep -E 'graphics.(allocator|composer|mapper)' "$d/display-hal.log" |head -8
done
echo '=critical'
for f in /sys/bus/platform/devices/1dfa000.crypto /sys/bus/platform/devices/c400000.spmi:pmic@0:adc@3100 /sys/bus/platform/devices/146aa94c.pil-reloc;do
 echo "$f driver=$(readlink "$f/driver"||echo unbound)"
done
ls /sys/bus/iio/devices/ |head -22
dmesg |grep -Ei 'spmi.adc|qcom-spmi|spmi-adc7|1dfa000|146aa94c|[Pp]robe of|[Pp]robe with driver|[Dd]eferred probe|firmware.*(failed|error -2)'|cut -c1-179|head -42
echo '=mempressure'
for f in /etc/mce/* /etc/dsme/*;do if [ -f "$f" ];then grep -HiE 'memnotify|mempressure' "$f" |head -5;fi;done
for d in /dev/memnotify /proc/meminfo /sys/fs/cgroup/memory /dev/memcg /sys/fs/cgroup/memory.pressure /sys/fs/cgroup/cgroup.controllers;do if [ -e "$d" ];then echo exists="$d";fi;done
cat /proc/cgroups |head -20
cat /proc/mounts |awk '$3~/^cgroup/{print $2,$3}'
