# Inspect the two still-running child processes from outside their own PID
# namespace, only after matching this root, its random session and its parent.
connections(){
 parent=$1
 [ -s evidence/report ] && grep -Fxq 'observer_exit=0' evidence/report ||return 0
 case "$mode" in health|named|stock|missing) ;;*)return 0;;esac
 local_count=0
 for kid in $(cat /proc/"$parent"/task/"$parent"/children);do
  [ "$(awk '/^Uid:/{print $2}' /proc/"$kid"/status 2>/dev/null||:)" = 501000 ] ||continue
  [ "$(stat -Lc %d:%i /proc/"$kid"/root 2>/dev/null||:)" = "$private_root" ] ||continue
  [ "$(readlink /proc/"$kid"/ns/pid 2>/dev/null||:)" = "$(readlink /proc/"$parent"/ns/pid)" ] ||continue
  [ "$(cat /proc/"$kid"/root/.session 2>/dev/null||:)" = "$top" ] ||continue
  parent_pair=$(awk '{print $4":"$22}' /proc/"$kid"/stat)
  [ "${parent_pair%:*}" = "$parent" ] ||continue
  target=$(stat -Lc %d:%i /proc/"$kid"/exe 2>/dev/null||:)
  if [ "$target" = "$(stat -Lc %d:%i system/bin/hwservicemanager)" ];then
   who=manager
  elif [ "$target" = "$(stat -Lc %d:%i vendor/bin/hw/android.hardware.health@2.1-service)" ];then
   who=service
   if grep -Fq '/vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so' /proc/"$kid"/maps;then
    echo "provider_library=android.hardware.health@2.0-impl-2.1-qti.so|bound=1"
   fi
  else continue;fi
  nsid=$(awk '/^NSpid:/{print $3}' /proc/"$kid"/status)
  for fd in /proc/"$kid"/fd/*;do
   [ "$(stat -Lc %d:%i "$fd" 2>/dev/null||:)" = "$(stat -Lc %d:%i dev/hwbinder)" ] ||continue
   echo "actual=$who|host_pid=$kid|private_pid=$nsid|start=${parent_pair#*:}|hwbinder=$(stat -Lc %t:%T "$fd")|dev=$(stat -Lc %d "$fd")"
   local_count=$((local_count+1));break
  done
 done
 echo "verified_handles=$local_count"
}
