#!/bin/sh
# Test socket only. Not installed or copied into either adaptation package.
# The phone is awake during this fixture, and uptime has the same epoch
# as monotonic time in this recorded boot (no successful suspends).
set -eu
[ "$(cat /sys/power/suspend_stats/success)" = 0 ] ||exit 91
now(){ awk '{printf "%.0f\n",$1*1000000}' /proc/uptime; }
sleep 0.22
t=$(now)
printf '0 200\n1 300\n%s 4096\nno-sample\n%s -1\n%s 1000001\n' "$((t+90000000))" "$t" "$t"
echo "fixture_invalid=6" >&2
sleep .16
for value in 0 9 10 79 80 399 400 2499 2500 0;do
 t=$(now)
 printf '%s %s\n' "$t" "$value"
 echo "fixture_sent=$value|t=$t" >&2
 sleep .1
 printf '%s 59999\n%s 59000\n' "$t" "$((t-1))"
 sleep .2
done
echo 'fixture_repeat_invalid=20' >&2
# Wait for the daemon to drop the only active subscription.
read -r ignored && exit 93
echo 'fixture_peer=closed' >&2

