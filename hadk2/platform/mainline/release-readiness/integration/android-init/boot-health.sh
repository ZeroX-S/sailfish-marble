#!/bin/sh
# Verifies an existing SFOS boot. Do not invoke a HAL, launch a service, or
# request a transition. Check both post-data and firmware handoff. Keep Android log contents inside the container.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
before(){
 p=$(lxc-info -n android -pH)
 [ "$(cat "/proc/$p/comm")" = init ] ||return 2
 echo "android=$p|start=$(awk '{print $22}' "/proc/$p/stat")|state=$(lxc-info -n android -sH)"
 echo "host=$(systemctl show droid-hal-init -p MainPID -p ActiveState -p NRestarts|tr '\n' '|')"
}
snapshot=$(before);echo "$snapshot"
/usr/libexec/marble-official/busybox timeout -k 1 29 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
set -o pipefail
[ "$(getprop ro.build.version.sdk)" = 32 ]
[ "$(getprop ro.product.vendor.device)" = marble ]
begin=$(date +%s)
echo "from_epoch=$begin"
for n in 1 2 3 4;do
 echo "window=$n|uptime=$(cut -d' ' -f1 /proc/uptime)|complete=$(getprop sys.boot_completed)|manager=$(getprop init.svc.hwservicemanager)|logging=$(getprop init.svc.logd)"
 for key in vendor.boot-hal-1-2 vendor.ipacm health-hal-2-1 vendor.audio-hal gnss_service vendor.camera-provider-2-7 vendor.sensors-hal-2-1-multihal;do
  echo "unit=$key|state=$(getprop init.svc.$key)|pid=$(getprop init.svc_debug_pid.$key)"
 done
 # Check init in the same PID namespace as the provider properties. Kernel
 # comm identifies the post-data script even when Android ps calls it "sh".
 anchor=$(awk '{print $22}' /proc/1/stat)
 [ "$(readlink /proc/1/exe)" = /system/bin/init ]
 for key in logd servicemanager hwservicemanager vndservicemanager;do
   pid=$(getprop init.svc_debug_pid.$key)
   case "$pid" in ''|*[!0-9]*|0|1)exit 15;;esac
   exe=$(readlink /proc/"$pid"/exe)
   [ "${exe##*/}" = "$key" ] ||exit 16
   proc=$(awk '{print $4":"$22":"$3}' /proc/"$pid"/stat)
   echo "core=$key|pid=$pid|job=$proc|state=$(getprop init.svc.$key)"
 done
 [ -d /dev ] && [ -d /data ] && [ -r /proc/1/task/1/children ]
 roots=$(awk '$5=="/dev"||$5=="/data"{for(i=6;i<=NF;i++)if($i=="-" && $(i+1)=="tmpfs")m[$5]=$1} END{if(!m["/dev"]||!m["/data"])exit 1;print m["/dev"]":"m["/data"]}' /proc/self/mountinfo)
 if [ -L /dev/.booting ];then exit 17
 elif [ -f /dev/.booting ];then marker=present
 elif [ -e /dev/.booting ];then exit 18
 else marker=absent;fi
 directory(){
    if [ -L "$1" ];then exit 19
    elif [ -d "$1" ];then stat -c '%u:%g:%a' "$1"
    elif [ ! -e "$1" ];then echo absent
    else exit 20;fi
 }
 vendor=$(directory /data/vendor_de/0/fpdata)
 system=$(directory /data/system/users/0/fpdata)
 jobs=0
 candidates=$(cat /proc/1/task/1/children)
 [ -n "$candidates" ]
 for p in $candidates;do
   [ -r "/proc/$p/comm" ] ||continue
   read -r comm < "/proc/$p/comm" ||continue
   [ "$comm" = on-post-data.sh ] ||continue
   [ "$(readlink /proc/"$p"/exe)" = /system/bin/sh ]
   rec=$(awk '{print $4":"$22}' "/proc/$p/stat")
   echo "pending=post-data|pid=$p|parent_start=$rec"
   jobs=$((jobs+1))
 done
 list=$(ps -A -o PID,PPID,NAME)
 clients=$(echo "$list"|awk '$3=="bootctl"{print $1} $1==1 && $3=="init"{seen=1} END{if(!seen)exit 1}')
 for p in $clients;do
   [ "$(readlink /proc/"$p"/exe)" = /system/bin/bootctl ]
   rec=$(awk '{print $4":"$22}' "/proc/$p/stat")
   echo "pending=bootctl|pid=$p|parent_start=$rec"
   jobs=$((jobs+1))
 done
 echo "init_start=$anchor|roots=$roots|marker=$marker|vendor=$vendor|system=$system|apex=$(getprop apexd.status)"
 [ "$vendor" = 1000:1000:700 ] && dir=yes ||dir=no
 echo "children=$jobs|after_post_data=$dir"
 [ "$n" = 4 ] ||sleep 4
done
finish=$(date +%s)
echo "until_epoch=$finish"
logcat -d -t 1800 -v epoch '*:I' |awk -v a="$begin" -v b="$finish" '
$1~/^[0-9]+[.][0-9]+$/ {
 t=int($1)
 if(t<=a)prev++
 if(t<a || t>b)next
 if($0~/HidlServiceManagement: Waited one second for android.hardware.boot@1.0::IBootControl\/default/)boot++
 if($0~/HidlServiceManagement: Waited one second for android.hardware.health@2.1::IHealth\/default/)health++
 if($0~/android.hardware.boot@1.2-impl-qti: Could not initialize BootControl module/)error++
}
END {print "prior_lines="prev+0"|boot_wait="boot+0"|boot_error="error+0"|health_wait="health+0}'
EOS
done_state=$(before)
echo "$done_state"
[ "$snapshot" = "$done_state" ]
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
