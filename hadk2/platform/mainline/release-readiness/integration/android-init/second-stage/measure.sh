# Only query the private service manager spawned by the new init. A
# missing declaration must remain unregistered for an identical client.
for f in /dev/__properties__ /dev/__properties__/properties_serial /dev/__properties__/property_info /linkerconfig/ld.config.txt /apex/com.android.runtime/bin/linker64 /apex/com.android.vndk.v32/lib64/libbase.so;do
 stat -Lc 'input=%n|mode=%a|owner=%u|bytes=%s' "$f" ||:
done
awk '$5=="/apex"||$5=="/linkerconfig"||$5=="/dev/hwbinder"{print "mounted=" $5 "|" $6}' /proc/1/mountinfo
echo "root_ready=$(getprop hwservicemanager.ready)|other_ready=$(/bin/busybox setuidgid 1000:1000 /system/bin/getprop hwservicemanager.ready)|other_api=$(/bin/busybox setuidgid 1000:1000 /system/bin/getprop ro.build.version.sdk)"
target=android.hardware.health@2.1::IHealth/default
manager=hwservicemanager
service=health-hal-2-1
now(){ cut -d' ' -f1 /proc/uptime; }
query(){ /bin/busybox timeout -k 1 4 /bin/busybox setuidgid 1000:1000 /system/bin/lshal "$@"; }
actor(){
 name=$1
 id=$(getprop init.svc_debug_pid."$name")
 state=$(getprop init.svc."$name")
 echo "actor=$name|pid=$id|state=$state|t=$(now)"
 case "$id" in ''|0|1|*[!0-9]*)exit 89;;esac
 [ "$state" = running ] ||exit 89
 file=$(tr '\000' '\n' </proc/"$id"/cmdline|head -1)
 stamp=$(awk '{print $22}' /proc/"$id"/stat)
 [ "$file" = "$2" ] && [ "$(awk '{print $4}' /proc/"$id"/stat)" = 1 ] ||exit 90
 [ "$(awk '/^Uid:/{print $2}' /proc/"$id"/status)" = 1000 ] ||exit 91
 grep -Eq '^CapEff:[[:space:]]+0+$' /proc/"$id"/status && grep -Eq '^NoNewPrivs:[[:space:]]+1$' /proc/"$id"/status ||exit 91
 echo "instance=$file|pid=$id|ticks=$stamp|parent=1|uid=1000|caps=0|nnp=1"
}
agent=/system/bin/hwservicemanager
server=/vendor/bin/hw/android.hardware.health@2.1-service
for n in binder hwbinder vndbinder;do
 [ -c "/dev/$n" ] && [ "$(stat -Lc %u "/dev/$n")" = 1000 ] ||exit 92
 stat -Lc "inside_node=$n|id=%t:%T|dev=%d|owner=%u" "/dev/$n"
done
[ -S /dev/socket/property_service ] && [ ! -e /bin/dispatch ] ||exit 93
actor "$manager" "$agent"
boss=$id:$stamp
[ -z "$(getprop init.svc.$service)" ] && [ -z "$(getprop init.svc_debug_pid.$service)" ] ||exit 94
echo "request=IHealth|before=absent|t=$(now)"
rc=0
query debug "$target" >early-query 2>err ||rc=$?
echo "initial_query=$rc|time=$(now)"
if [ "$rc" != 128 ] || [ -s early-query ] || ! grep -Fxq "$target does not exist, or no permission to connect." err;then
 head -5 err |cut -c1-148;exit 95
fi
# Query the two actual interfaces. Do not walk unrelated Binder processes.
if [ "$mode" = missing ] || [ "$mode" = stock ];then
 for x in 1 2 3 4;do
   sleep 1.6
   [ -z "$(getprop init.svc.$service)" ] && [ -z "$(getprop init.svc_debug_pid.$service)" ] ||exit 98
   echo "absent=$x|time=$(now)"
 done
 rc=0
 query debug "$target" >late-query 2>err ||rc=$?
 [ "$rc" = 128 ] && [ ! -s late-query ] && grep -Fxq "$target does not exist, or no permission to connect." err ||exit 98
 [ -z "$(getprop init.svc.$service)" ] && [ -z "$(getprop init.svc_debug_pid.$service)" ] ||exit 98
 echo "negative=absent|requests=2|health_services=0"
else
 sleep .55
 actor "$service" "$server"
 job=$id:$stamp
 n=0
 while ! grep -Fq '|HidlServiceManagement|Registered android.hardware.health@2.1::IHealth/default' logd;do
   n=$((n+1))
   [ "$n" -lt 72 ] ||exit 99
   sleep .09
 done
 echo "observed_registration=$(now)|ticks=$n"
 actor "$service" "$server"
 [ "$job" = "$id:$stamp" ]
 for x in first second;do
   echo "sample_at=$x|t=$(now)"
   for f in capacity status health present temp voltage_now current_now charge_counter cycle_count charge_full charge_full_design technology;do
    echo "reference=$f|$(cat /sys/class/power_supply/qcom-battmgr-bat/"$f")"
   done
   for n in qcom-battmgr-wls qcom-battmgr-usb ucsi-source-psy-pmic_glink.ucsi.01;do
    echo "power_ref=$n|online=$(cat /sys/class/power_supply/"$n"/online)"
   done
   endpoint=$target
   if [ "$x" = second ];then endpoint=android.hardware.health@2.0::IHealth/default;fi
   rc=0
   query debug "$endpoint" >answer 2>err ||rc=$?
   echo "endpoint=$endpoint|rc=$rc"
   if [ "$rc" != 0 ] || [ -s err ];then head -6 err |cut -c1-176;exit 100;fi
   grep -E '^(ac:|status:|level:|cycle count:|charge counter:|Full charge:|getHealthInfo )' answer |cut -c1-1250
   [ "$(grep -c '^getHealthInfo ' answer)" = 1 ]
   echo "query=$x|exit=0"
   if [ "$x" = first ];then sleep 1;fi
 done
 actor "$service" "$server"
 [ "$job" = "$id:$stamp" ]
 echo "positive=health|requests=1|health_services=1|reads=2"
fi
actor "$manager" "$agent"
[ "$boss" = "$id:$stamp" ]
