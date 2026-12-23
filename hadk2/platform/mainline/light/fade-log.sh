#!/bin/sh
# Extract only display timings and counts from this boot.
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|mce=$(pidof mce)|lipstick=$(pidof lipstick)"
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 12 taskset -c 0 nice -n 19 journalctl -b -u mce -o short-monotonic --no-pager |awk '
/^\[ *[0-9]+[.]/{
 t=$0;sub(/^\[ */,"",t);sub(/\].*/,"",t)
 if(!n++)first=t;last=t
 kind=""
 if ($0~/brightness: can.t flush .*brightness: Invalid argument/)kind="flush-invalid"
 else if ($0~/brightness: can.t (write|open|flush|seek)/)kind="write-other"
 else if($0~/backlight|brightness:/)kind="backlight"
 if($0~/display state|display_state|display status|display_status/ && $0~/ON|OFF|DIM|POWER_/) {
  kind="state";if(match($0,/(ON|OFF|DIM|POWER_DOWN|POWER_UP)[^A-Z]*$/)){kind=substr($0,RSTART,RLENGTH);sub(/[^A-Z_].*/,"",kind)}
 }
 if(kind!=""){
  c[kind]++
  if(t+0>79000)print "at=" t "|event="kind
  if(kind=="flush-invalid"){if(!e++)initial=t;end=t}
 }
}
END{print "journal="n"|first="first"|last="last"|invalid="e+0"|start="initial"|end="end;for(k in c)print "count="k"|"c[k]}'
"$bb" timeout -k 1 10 taskset -c 0 nice -n 19 journalctl -k -b --no-pager -o short-monotonic|awk 'tolower($0)~/dsi|panel|drm|backlight/ && tolower($0)~/fail|error|invalid|timeout|warn|off|disabled/ {n++; if(n<=6 || $0~/^\[ *(799[0-9][0-9]|800[0-9][0-9])[.]/)print substr($0,1,196)} END{print "kernel_total="n+0}'
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
