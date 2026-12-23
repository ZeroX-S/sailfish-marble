#!/bin/busybox sh
# Disposable LXC client. Single fixed manager and system-UID IHealth, no device operations.
set -eu
[ "$$" = 1 ] && [ "$(id -u)" = 1000 ] && [ "$(id -g)" = 1000 ] ||exit 40
[ ! -e /dev/socket/property_service ] && [ ! -e /dev/socket/logdw ] ||exit 41
for k in /sys/power /dev/dri /dev/input /dev/snd /dev/kmsg /dev/block /dev/video0 /dev/rtc0 /dev/alarm /run/dbus /home /vendor/bin/install-recovery.sh;do
 [ ! -e "$k" ] && [ ! -L "$k" ] ||exit 42
done
for k in binder hwbinder vndbinder;do
 [ -c "/dev/$k" ] ||exit 43
 stat -Lc "guest_node=$k|id=%t:%T|mount=%d|ino=%i" "/dev/$k"
done
for k in system vendor dev/__properties__ apex/com.android.runtime apex/com.android.vndk.current apex/com.android.vndk.v32 \
 sys/class/power_supply/qcom-battmgr-bat sys/class/power_supply/qcom-battmgr-usb sys/class/power_supply/qcom-battmgr-wls sys/class/power_supply/ucsi-source-psy-pmic_glink.ucsi.01;do
 awk -v p="/$k" '$5==p {if($6 !~ /(^|,)ro(,|$)/) bad=1; n++} END{exit bad||n!=1}' /proc/1/mountinfo
 echo "read_only=$k"
done
sha256sum -c - <<'PINS'
6580d0165d851ad56c9ca2f59d1011700602bb7c4c1eb42a679d6b885d83a94e  apex/com.android.vndk.v32/lib64/libbase.so
de69459c1ffb5f0964a8361e96b83f0ac6e97449a5fba31687a464b9259ea83f  linkerconfig/ld.config.txt
e1fe0a0138d77f0e131cd10ef5546afcff20f34d3a055f1aa079fb6d7aa0ec62  system/bin/hwservicemanager
5c9244487f50faa0a10d67e5bff097452afb0a340e24044e4a7774bca12f446d  system/bin/lshal
4a582bc4b87ca3cbe82efc1c71d88a2588b52f304d61836e1203e958d37e3e03  vendor/bin/hw/android.hardware.health@2.1-service
796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08  vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
d79a8058bf0dd9d4cf7bf65f6ef2f47c3fd9452e641ebc746465d619aabb509c  vendor/etc/vintf/manifest/android.hardware.health@2.1.xml
d3480759cf930f681617ddf3ceb5dd49b8782c945c2259cf95d3480d0d168a60  apex/com.android.runtime/bin/linker64
ef67b8beaadcbd81580803df8aedb425d2b9529bacf7bb3734f279dd86dfee42  vendor/etc/init/vendor.sensors.sscrpcd.rc
183f34902ec6d14ada70658e4e883663d05146a000b97ceb3b8e3cc19b2cddec  vendor/etc/init/android.hardware.health@2.1-service.rc
PINS
ulimit -c 0
ulimit -t 8
# Keep BusyBox ahead of Android tools for the validation program.
export PATH=/bin:/system/bin:/vendor/bin ANDROID_ROOT=/system ANDROID_DATA=/data ANDROID_ART_ROOT=/apex/com.android.art
export ANDROID_I18N_ROOT=/apex/com.android.i18n ANDROID_TZDATA_ROOT=/apex/com.android.tzdata LANG=C
cd /evidence
[ "$(/system/bin/getprop ro.build.version.sdk)" = 32 ]
[ "$(/system/bin/getprop ro.product.vendor.device)" = marble ]
echo "android_sdk=32|uid=$(id -u)|controlled_device_paths=0"
finish(){
 r=$?
 trap - EXIT
 if [ -f control ];then cat control;fi
 if [ "$r" != 0 ];then
   for f in processes lookup-err list-err err;do [ ! -s "$f" ] ||tail -6 "$f" |cut -c1-185;done
 fi
 echo "guest_health_exit=$r"
 exit "$r"
}
trap finish EXIT
actor(){
 pid=$1
 [ "$(readlink /proc/$pid/exe)" = "$2" ]
 grep -Eq '^CapEff:[[:space:]]+0+$' /proc/"$pid"/status
 grep -Eq '^CapBnd:[[:space:]]+0+$' /proc/"$pid"/status
 grep -Eq '^NoNewPrivs:[[:space:]]+1$' /proc/"$pid"/status
 [ "$(awk '/^Uid:/{print $2}' /proc/"$pid"/status)" = 1000 ]
 echo "actor=$2|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)|uid=1000|caps=0|nnp=1"
}
bound(){
 own=0
 for fd in /proc/"$1"/fd/*;do
   case "$(readlink "$fd" || :)" in */hwbinder)
     [ "$(stat -Lc %t:%T "$fd")" = "$(stat -Lc %t:%T /dev/hwbinder)" ] ||exit 51;own=1;;
   esac
 done
 [ "$own" = 1 ]
 echo "bound=$1|hwbinder=$(stat -Lc %t:%T /dev/hwbinder)"
}
clock(){ cut -d' ' -f1 /proc/uptime; }
/bin/dispatch >control 2>&1 &
broker=$!
sleep .75
actor "$broker" /bin/dispatch
[ -S /dev/socket/property_service ]
manager=$(cat manager.pid)
actor "$manager" /system/bin/hwservicemanager
[ ! -e service.pid ]
target=android.hardware.health@2.1::IHealth/default
echo "service_before=absent|at=$(clock)"
first=0
/system/bin/lshal debug "$target" >early 2>lookup-err ||first=$?
[ "$first" = 128 ] && [ ! -s early ] ||exit 53
grep -Fxq "$target does not exist, or no permission to connect." lookup-err
echo "demand=observed|first=$first|initial_return=$(clock)"
tries=0
while [ ! -s service.pid ];do
 tries=$((tries+1))
 [ "$tries" -lt 18 ] ||exit 54
 sleep .1
done
svc=$(cat service.pid)
echo "spawned_at=$(clock)|pid=$svc"
sleep .4
actor "$svc" /vendor/bin/hw/android.hardware.health@2.1-service
scan(){
 rc=0
 /system/bin/lshal -i --types=b >list 2>list-err ||rc=$?
 case "$rc" in
  0) :;;
  72) grep -q 'no information for PID' list-err
      if grep -vF 'no information for PID' list-err|grep -q '[^[:space:]]';then exit 56;fi;;
  *)exit 55;;
 esac
 grep -Fxq 'android.hidl.manager@1.2::IServiceManager/default' list
 count=$(grep -Ec '^android[.]hardware[.]health@2[.][01]::IHealth/default$' list ||:)
 echo "scan=$1|t=$(clock)|interfaces=$count|rc=$rc"
}
for n in 1 2 3 4 5 6 7 8 9;do
 scan "$n"
 [ "$count" = 2 ] && break
 sleep .9
done
[ "$count" = 2 ] ||exit 58
sample(){
 echo "sample_at=$1|t=$(clock)"
 for f in capacity status health present temp voltage_now current_now charge_counter cycle_count charge_full charge_full_design technology;do
   echo "reference=$f|$(cat /sys/class/power_supply/qcom-battmgr-bat/"$f")"
 done
 for x in qcom-battmgr-wls qcom-battmgr-usb ucsi-source-psy-pmic_glink.ucsi.01;do
   echo "power_ref=$x|online=$(cat /sys/class/power_supply/"$x"/online)"
 done
 /system/bin/lshal debug "$target" >out 2>err
 [ ! -s err ]
 grep -E '^(ac:|status:|level:|cycle count:|charge counter:|Full charge:|getHealthInfo )' out|cut -c1-1250
 grep -q '^getHealthInfo ' out
 echo "query=$1|exit=0"
}
sample first
sleep 1
scan final
[ "$count" = 2 ]
sample second
actor "$manager" /system/bin/hwservicemanager
actor "$svc" /vendor/bin/hw/android.hardware.health@2.1-service
grep -Fq '/vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so' /proc/"$svc"/maps
bound "$svc";bound "$manager"
touch done
wait "$broker"
echo 'health_endpoint=verified|production_init=0|ipa_started=0|boot_started=0'
