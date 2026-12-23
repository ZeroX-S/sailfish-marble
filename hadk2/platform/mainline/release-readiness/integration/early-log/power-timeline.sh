#!/bin/sh
# Count only timestamps of display/GPU transitions, no input or application text.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
bb=/usr/libexec/marble-official/busybox
for which in k m;do
 case "$which" in
   k)set -- -k;;
   m)set -- -u mce.service;;
 esac
 "$bb" timeout -k 1 9 taskset -c 0 nice -n 19 journalctl --no-pager -b "$@" -o short-monotonic | awk -v stream="$which" '
 /^\[[[:space:]]*[0-9]+[.][0-9]+\]/ {
    split($0,x,"]");sub(/^\[[ ]*/,"",x[1]); time=x[1]+0
    if(!n++) first=x[1]
    last=x[1]
    line=tolower($0);tag=""
    if(stream=="k") {
       if(line~/kgsl.*(wake|power|resume|suspend|state)/)tag="kgsl-power"
       if(line~/(dsi|panel|sde|dpu).*(power|suspend|resume|unblank|blank|enabled|disabled)/)tag="panel-power"
       if(line~/drm.*(blank|power|suspend|resume)/)tag="drm-power"
    } else {
       if(line~/display.*(power|state|on|off|dim|blank)/)tag="display"
       if(line~/backlight.*(bright|level|value)/)tag="brightness"
    }
    if(tag!="") {
        count[tag]++
        if((time>=29338&&time<=29359)||(time>=31084&&time<=31105)||(time>=34463&&time<=34487)||
           (time>=36631&&time<=36653)||(time>=37852&&time<=37873)||(time>=41100&&time<=41140)){
             hit++
             if(hit<120)print "trace="stream"|"x[1]"|"tag
        }
    }
 }
 END{print "scan="stream"|entries="n+0"|first="first"|last="last"|matches="hit+0;for(tag in count)print "sum="stream"|"tag"|"count[tag]}'
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
