#!/bin/sh
# No property writes. Report the named init jobs and their known files only.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
/usr/libexec/marble-official/busybox timeout -k 1 12 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'INNER'
set -eu
export PATH=/system/bin
[ "$(getprop ro.build.version.sdk)" = 32 ]
[ "$(getprop ro.product.vendor.device)" = marble ]
for n in 1 2;do
 echo "pass=$n|uptime=$(cut -d ' ' -f1 /proc/uptime)|complete=$(getprop sys.boot_completed)|apex=$(getprop apexd.status)"
 for file in /dev/.booting /data/vendor_de/0/fpdata /data/system/users/0/fpdata /data/phh/empty_dir /proc/1/task/1/children;do
   if [ -e "$file" ];then stat -c 'exists=%n|type=%F|%u:%g:%a:%s' "$file";else echo "missing=$file";fi
 done
 awk '$5=="/data"||$5=="/dev"||$5=="/data/phh"{for(i=6;i<=NF;i++)if($i=="-"){print "mount="$5"|type="$(i+1)"|id="$1;break}}' /proc/self/mountinfo
 for name in hwservicemanager logd servicemanager vndservicemanager vendor.boot-hal-1-2 health-hal-2-1;do
   pid=$(getprop init.svc_debug_pid.$name)
   info=absent
   if [ -n "$pid" ] && [ -f "/proc/$pid/stat" ];then
    info=$(awk '{print $4":"$22}' "/proc/$pid/stat" 2>/dev/null ||echo lost)
   fi
   echo "service=$name|$(getprop init.svc.$name)|pid=$pid|parent_start=$info"
 done
 ps -A -o PID,PPID,NAME,COMM |awk '$1==1 || $1==90 || $1==114 || $2==90 || /bootctl|on-post-data/ {print "job="$0}'
 for p in 1 90 114;do
    if [ -e /proc/$p/stat ];then echo "proc=$p|comm=$(cat /proc/$p/comm)|exe=$(readlink /proc/$p/exe)|parent_start=$(awk '{print $4":"$22}' /proc/$p/stat)";fi
 done
 [ "$n" = 2 ] ||sleep 1
done
INNER
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
