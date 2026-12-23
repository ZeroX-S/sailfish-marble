#!/bin/busybox sh
set -eu
export PATH=/bin:/system/bin:/vendor/bin LC_ALL=C
cd /evidence
finish(){
 code=$?
 trap - EXIT
 echo "observer_exit=$code"
 if [ "$code" = 0 ];then echo ok >done;else echo failed >done;fi
 exit "$code"
}
trap finish EXIT
poll(){
 n=0
 until [ -s "$1" ];do
   n=$((n+1));[ "$n" -lt 70 ] ||exit 81;sleep .08
 done
}
sample(){
 [ "$(readlink /proc/1/exe)" = /system/bin/init ]
 [ "$(tr '\000' ' ' </proc/1/cmdline)" = '/system/bin/init second_stage ' ]
 echo "init_phase=$1|start=$(awk '{print $22}' /proc/1/stat)|uid=$(awk '/^Uid:/{print $2}' /proc/1/status)|ticks=$(cut -d' ' -f1 /proc/uptime)"
 [ -S /dev/socket/property_service ]
 [ "$(getprop ro.build.version.sdk)" = 32 ] && [ "$(getprop ro.product.vendor.device)" = marble ] ||exit 82
 echo "private_prop=$(stat -c %d:%i /dev/socket/property_service)|api=$(getprop ro.build.version.sdk)|board=$(getprop ro.product.vendor.device)|coldboot=$(getprop ro.cold_boot_done)"
 for key in vendor.boot-hal-1-2 vendor.ipacm;do
  [ -z "$(getprop init.svc.$key)" ] && [ -z "$(getprop init.svc_debug_pid.$key)" ] ||exit 83
 done
}
poll entered
sample before
echo "selectors=$(getprop ro.boot.product.hardware.sku):$(getprop ro.boot.product.vendor.sku)"
[ "$(getprop ro.boot.product.hardware.sku):$(getprop ro.boot.product.vendor.sku)" = marble:ukee ] ||exit 88
[ -f /dev/.booting ] && [ ! -e /data/phh ] && [ ! -e /data/vendor_de/0/fpdata ] && [ ! -e /data/system/users/0/fpdata ] ||exit 84
echo "before=blocked|booting=1|phh=0|vendor=0|system=0"
echo 1 >release
poll firmware
sample after
[ ! -e /dev/.booting ] && [ -d /data/phh/empty_dir ] ||exit 85
for d in /data/vendor_de/0/fpdata /data/system/users/0/fpdata;do
 fields=$(stat -c %u:%g:%a "$d")
 echo "after=$d|owner=$fields"
 [ "$fields" = 1000:1000:700 ] ||exit 86
done
[ "$(getprop ro.keymaster.mod)" = 'AOSP on ARM64' ] ||exit 87
echo "firmware_phase=complete|booting=0|phh=1|bootctl=absent|ipacm=absent|post_data=returned"
mode=$(cat /mode)
if [ "$mode" != events ] && [ "$mode" != preflight ];then . /measure.sh;fi
sleep .4
sample final
echo "probe=complete|mode=$mode"
