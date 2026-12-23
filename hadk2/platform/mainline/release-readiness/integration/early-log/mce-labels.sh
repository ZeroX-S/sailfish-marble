#!/bin/sh
# Only an allowlisted vocabulary of display states. No other data or raw lines.
set -eu
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
/usr/libexec/marble-official/busybox timeout -k 1 9 taskset -c 0 nice -n 19 journalctl -b -u mce.service --no-pager -o short-monotonic |awk '
 /^\[[[:space:]]*[0-9]+[.][0-9]+\]/ {
  split($0,x,"]");sub(/^\[[ ]*/,"",x[1]);t=x[1]
  if(tolower($0)!~/(display|backlight)/)next
  line=tolower($0);sub(/^.*mce\[[0-9]+\]: /,"",line)
  gsub(/[^a-z_]+/," ",line)
  n=split(line,w," ")
  vocab=""
  for(i=1;i<=n;i++)if(w[i]~/^(display|display_state|display_state_curr|display_state_next|state|target|backlight|request|requested|power|power_down|power_up|dim|on|off|lpm_on|lpm_off|start|end|transition|current|brightness|status|blank|unblank|change|changed|fade|failed|timeout|resume|suspend|renderer|enabled|disabled|error|retry|server|invalid|level)$/)vocab=vocab" "w[i]
  if(vocab!="")print "state="t"|"substr(vocab,2)
 }'
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
