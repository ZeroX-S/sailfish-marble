#!/bin/sh
# Metadata only. No sysfs writes, requests, timers or RTC access.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
echo "kernel=$(uname -r)"
for path in /sys/power/mem_sleep /sys/power/state /sys/power/suspend_stats/success /sys/power/suspend_stats/fail /sys/class/rtc/rtc0/name /sys/class/rtc/rtc0/device/power/wakeup /sys/devices/system/cpu/cpuidle/current_driver /sys/devices/system/cpu/cpuidle/current_governor /sys/devices/system/cpu/online;do
 if [ -r "$path" ];then echo "read=$path|$(cat "$path")";else echo "missing=$path";fi
done
for d in /sys/devices/system/cpu/cpu[0-9]*/cpuidle/state*;do
 [ -r "$d/name" ] || continue
 code=absent
 if [ -r "$d/s2idle/usage" ];then code=$(cat "$d/s2idle/usage");fi
 echo "idle=${d#/sys/devices/system/cpu/}|name=$(cat "$d/name")|s2idle=$code"
done
for f in /sys/power/wake_lock /sys/power/wake_unlock /sys/power/autosleep;do
 if [ ! -e "$f" ];then echo "missing=$f";else echo "available=$f";fi
done
sha256sum /usr/sbin/dsme-server /usr/lib64/dsme/iphb.so /usr/lib64/libiphb.so.0.0.0
echo "dsme=$(pidof dsme-server)"
echo "failed=$(systemctl --failed --no-legend|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
