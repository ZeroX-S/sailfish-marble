#!/bin/sh
# Examine machine-owned runtime counters only. No app names or arguments.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(uname -r)" = 7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
getconf CLK_TCK ||:
for pass in 1 2;do
 echo "sample=$pass|uptime=$(cut -d' ' -f1 /proc/uptime)|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|gpu=$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)"
 # One process, no fork per PID. Cut all task names; group by kernel ID.
 awk '
 BEGIN{
    while((getline line < "/proc/stat")>0) if(line~/^(cpu |ctxt |intr |processes )/){split(line,x," "); if(x[1]=="cpu")print "cpu="x[2]+x[3]+x[4]+x[7]+x[8]"|idle="x[5];else print x[1]"="x[2]}
    close("/proc/stat")
    for(i=1;i<ARGC;i++){
        src=ARGV[i];if((getline rec <src)>0){
          split(rec,k," ");p=k[1];sub(/^.*\) /,"",rec);split(rec,k," ")
          if(k[12]+k[13]+k[14]+k[15]>12)
           print "counter="p"|"k[20]"|"k[12]+k[13]"|"k[14]+k[15]
        }
        close(src)
    }
    exit
 }' /proc/[0-9]*/stat
 awk '{sum=0; for(i=2;i<10;i++)sum+=$i; if(sum>100000 || $0~/adreno|kgsl|gmu/) print "irq="$1"|"sum}' /proc/interrupts
 if [ "$pass" = 1 ];then sleep 15;fi
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
