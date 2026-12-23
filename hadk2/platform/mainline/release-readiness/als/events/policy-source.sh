#!/bin/sh
# Synthetic light path inside the private test socket.
set -eu
[ "$(cat /sys/power/suspend_stats/success)" = 0 ] ||exit 91
sleep 0.25
for value in 0 2500 0;do
 t=$(awk '{printf "%.0f\n",$1*1000000}' /proc/uptime)
 printf '%s %s\n' "$t" "$value"
 echo "policy_input=$value|t=$t" >&2
 sleep 1.85
done
read -r ignored && exit 93
echo 'fixture_peer=closed' >&2
