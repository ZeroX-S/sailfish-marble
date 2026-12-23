#!/bin/sh
# Report only capability availability and existing timer subscriptions.
# No changes to privileges, existing timers, services or system wake policy.
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
pid=$(pidof dsme-server)
[ -n "$pid" ] && [ "$(readlink /proc/"$pid"/exe)" = /usr/sbin/dsme-server ] || exit 2
printf 'server=%s\n' "$pid"
eff=$(awk '$1=="CapEff:" {print $2}' /proc/"$pid"/status)
echo "block_suspend=$(( (0x$eff >> 36) & 1 ))|wake_alarm=$(( (0x$eff >> 35) & 1 ))"
for p in /proc/"$pid"/fdinfo/*;do
 awk '$1=="tfd:" {print $2,$4}' "$p"|while read -r fd events;do
  [ "$(readlink "/proc/$pid/fd/$fd"||:)" = 'anon_inode:[timerfd]' ] || continue
  clock=$(awk '$1=="clockid:" {print $2}' "/proc/$pid/fdinfo/$fd")
  echo "timerfd_clock=$clock|wake_flag=$(( (0x$events >> 29) & 1 ))"
 done
done
echo "success=$(cat /sys/power/suspend_stats/success)"
echo "failed=$(systemctl --failed --no-legend|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
