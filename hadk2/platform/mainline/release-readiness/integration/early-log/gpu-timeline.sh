#!/bin/sh
# Only numeric kernel event metadata. Do not start GPU or Wayland clients.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
echo "up=$(cut -d' ' -f1 /proc/uptime)"
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 10 taskset -c 0 nice -n 19 journalctl --no-pager -b -k -o short-monotonic |awk '
 /^\[[[:space:]]*[0-9]+[.][0-9]+\]/ {
   split($0,x,"]");sub(/^\[[ ]*/,"",x[1]); t=x[1]
   if(!n++)first=t
   last=t
   if(tolower($0)~/kgsl/ && tolower($0)~/ahb/) {
      ahb++
      a=b=""
      for(i=1;i<=NF;i++) {
        if($i~/^CP_RL_ERROR_DETAILS_0:0x[0-9a-fA-F]+$/)a=substr($i,index($i,":")+1)
        if($i~/^CP_RL_ERROR_DETAILS_1:0x[0-9a-fA-F]+$/)b=substr($i,index($i,":")+1)
      }
      if(a=="" || b=="")bad++
      else print "event="t"|"a"|"b
   }
   if(tolower($0)~/kgsl/ && tolower($0)~/(gpu fault|gpu hang|reset failed|runtime pm usage count underflow)/)fault++
   if(tolower($0)~/qcom.*adc.*(error|failed|no channels)/)adc++
   if(tolower($0)~/watchdog.*(bark|lockup|hung|timeout)/)dog++
   if($0~/BUG: |Kernel panic|Oops: |WARNING: CPU:|Unable to handle kernel/)oops++
 }
 END{if(!n)exit 4;print "scan="n"|first="first"|last="last"|ahb="ahb+0"|unclassified="bad+0"|gpu_fault="fault+0"|adc="adc+0"|watchdog="dog+0"|oops="oops+0}'
p=$(pidof lipstick)
echo "compositor=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
awk '/adreno.*\.so|libEGL_adreno|libGLESv2_adreno/{vendor++} /libvulkan_freedreno|marble-turnip|marble-private-turnip/{private++} END {print "renderer_maps=vendor:"vendor+0"|private:"private+0}' /proc/"$p"/maps
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
