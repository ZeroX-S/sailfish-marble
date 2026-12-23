# Private hwservicemanager and Health only. The temporary PID 1 owns all
# children. No action targets the real Android namespace or the real daemons.
set -eu
[ "$$" = 1 ]
proof(){
 proc="$r/proc/$1"
 kill -0 "$1" ||return 1
 [ "$(awk '/^Uid:/{print $2}' "$proc/status")" = 1000 ] ||return 1
 [ "$(awk '/^Gid:/{print $2}' "$proc/status")" = 1000 ] ||return 1
 grep -Eq '^CapEff:[[:space:]]+0+$' "$proc/status" ||return 1
 grep -Eq '^NoNewPrivs:[[:space:]]+1$' "$proc/status" ||return 1
 [ "$(readlink "$proc/ns/pid")" = "$(readlink "$r/proc/1/ns/pid")" ] ||return 1
 [ "$(stat -Lc %d:%i "$proc/exe")" = "$(stat -Lc %d:%i "$r$2")" ] ||return 1
 echo "actor=$2|pid=$1|uid=1000|caps=0|nnp=1"
}
manager=/system/bin/hwservicemanager
svc=/vendor/bin/hw/android.hardware.health@2.1-service
sys=$r/sys/class/power_supply
bat=/sys/class/power_supply/qcom-battmgr-bat
visible=$sys/qcom-battmgr-bat
[ "$mode" != named ] ||visible=$sys/battery
reference(){
 echo "sample_at=$1|t=$(cut -d' ' -f1 /proc/uptime)"
 if [ "$mode" != bare ];then
  for f in capacity status health present temp voltage_now current_now charge_counter cycle_count charge_full charge_full_design technology;do
   [ "$(stat -Lc %d:%i "$bat/$f")" = "$(stat -Lc %d:%i "$visible/$f")" ]
   echo "reference=$f|$(cat "$bat/$f")"
  done
  for n in qcom-battmgr-wls qcom-battmgr-usb ucsi-source-psy-pmic_glink.ucsi.01;do
    [ ! -e "$sys/$n/online" ] || echo "power_ref=$n|online=$(cat "$sys/$n/online")"
  done
 fi
}
identify(){
 proof "$sp" "$manager"
 proof "$hp" "$svc"
 grep -Fq '/vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so' "$r/proc/$hp/maps"
 for n in "$sp" "$hp";do
  own=0
  for f in "$r/proc/$n"/fd/*;do
   dest=$(readlink "$f" ||:)
   case "$dest" in
    */hwbinder) [ "$(stat -Lc %t:%T "$f")" = "$(stat -Lc %t:%T "$r/dev/hwbinder")" ] ||exit 57;own=1;;
   esac
  done
  [ "$own" = 1 ]
  echo "bound=$n|hwbinder=$(stat -Lc %t:%T "$r/dev/hwbinder")|rss=$(awk '/^VmRSS:/{print $2}' "$r/proc/$n/status")"
 done
}
inventory(){
 rc=0
 (actor /system/bin/lshal -i --types=b) >lab/list 2>lab/list-error ||rc=$?
 case "$rc" in
  0) :;;
  72) grep -Fq 'no information for PID' lab/list-error ||exit 55
      if grep -vF 'no information for PID' lab/list-error |grep -q '[^[:space:]]';then exit 56;fi;;
  *) head -13 lab/list;exit 50;;
 esac
 grep -Fxq 'android.hidl.manager@1.2::IServiceManager/default' lab/list
 count=$(grep -Ec '^android\.hardware\.health@2\.[01]::IHealth/default$' lab/list ||:)
 echo "list=$1|tick=$(cut -d' ' -f1 /proc/uptime)|interfaces=$count|status=$rc|wait=$(cat "$r/proc/$hp/wchan")"
 grep -E '^android.hardware.health' lab/list ||:
}
dump(){
 reference "$1"
 (actor /system/bin/lshal debug android.hardware.health@2.1::IHealth/default) >lab/output 2>lab/query-errors || { head -6 lab/query-errors;exit 46; }
 grep -E '^(ac:|status:|level:|cycle count:|charge counter:|Full charge:|getHealthInfo )' lab/output|cut -c1-1250
 grep -q '^getHealthInfo ' lab/output
 [ ! -s lab/query-errors ] || { head -6 lab/query-errors;exit 47; }
 echo "query=$1|exit=0"
}
trap 'rc=$?;trap - EXIT; for tag in hsm daemon list-error;do if [ -s "lab/$tag" ];then echo "diagnostic=$tag";tail -10 "lab/$tag"|cut -c1-175;fi;done;exit "$rc"' EXIT
actor "$manager" >lab/hsm 2>&1 &
sp=$!
sleep .75
proof "$sp" "$manager" || { echo 'manager=unavailable';exit 42; }
echo "launch_uptime=$(cut -d' ' -f1 /proc/uptime)"
actor "$svc" >lab/daemon 2>&1 &
hp=$!
sleep 1
identify
inventory initial
if [ "$mode" = deferred ] || [ "$mode" = full ];then
 [ ! -e "$sys/battery" ] && [ ! -L "$sys/battery" ] ||exit 52
 for n in 2 3 4 5 6 7 8;do
  sleep .9;inventory "before$n"
  [ "$count" = 0 ] ||break
  [ "$mode" != deferred ] ||break
 done
 if [ "$mode" = deferred ];then
  [ "$count" = 0 ] ||exit 58
  ln -s qcom-battmgr-bat "$sys/battery"
  [ "$(stat -Lc %d:%i "$sys/battery/capacity")" = "$(stat -Lc %d:%i "$bat/capacity")" ]
  echo "late_alias=battery|source=real|t=$(cut -d' ' -f1 /proc/uptime)"
  sleep 1
  inventory restored
 else
  for n in 9 10;do
   [ "$count" = 0 ] ||break
   sleep 3;inventory "before$n"
   [ "$count" = 0 ] ||break
  done
  if [ "$count" = 0 ];then
   identify;echo "control=not-registered|through_last_poll=1";exit 0
  fi
 fi
fi
[ "$count" = 2 ] ||exit 48
echo "private_registration=present"
dump first
sleep 1
inventory final
[ "$count" = 2 ] ||exit 54
dump second
identify
echo "isolated_health=complete|mode=$mode"
