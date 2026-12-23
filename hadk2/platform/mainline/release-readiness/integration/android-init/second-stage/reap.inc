# User namespace entry can clear a parent-death signal. Always reap the actual
# private PID 1, identified by this invocation's nonce, root inode and PID map.
echo "$top" > .session
chmod 444 .session
private_root=$(stat -Lc %d:%i .)
proc_parent=$(readlink /proc/self/ns/pid)
unshare --mount --pid --fork --kill-child --mount-proc --propagation private sh "$top/enter.sh" "$r" </dev/null > "$top/ram/control" 2>&1 &
keeper=$!
ticks=$(awk '{print $22}' /proc/$keeper/stat)
owned_init(){
 q=/proc/$1
 [ -r "$q/status" ] && [ "$(awk '/^NSpid:/{print NF":"$2":"$3}' "$q/status" 2>/dev/null)" = "3:$1:1" ] &&
 [ "$(awk '/^Uid:/{print $2}' "$q/status" 2>/dev/null)" = 500000 ] &&
 [ "$(readlink "$q/ns/pid" 2>/dev/null)" != "$proc_parent" ] &&
 [ "$(stat -Lc %d:%i "$q/root" 2>/dev/null)" = "$private_root" ] &&
 [ "$(cat "$q/root/.session" 2>/dev/null)" = "$top" ] &&
 [ "$(stat -Lc %d:%i "$q/exe" 2>/dev/null)" = "$(stat -Lc %d:%i system/bin/init)" ]
}
reap(){
 # Also handle an orphaned namespace if an intermediate wrapper died.
 for p in $(awk '$1=="Uid:"&&$2==500000{print FILENAME}' /proc/[0-9]*/status 2>/dev/null |cut -d/ -f3);do
   owned_init "$p" ||continue
   connections "$p" ||echo link_check=failed
   stamp=$(awk '{print $22}' /proc/"$p"/stat)
   echo "reaping=$p|pidns=$(readlink /proc/$p/ns/pid)|ticks=$stamp|uid=500000|local_pid=1"
   owned_init "$p" && [ "$(awk '{print $22}' /proc/"$p"/stat)" = "$stamp" ] && kill -KILL "$p" ||return 61
 done
}
stop_child(){
 reap
 wait_count=0
 while [ -r /proc/"$keeper"/stat ] && [ "$wait_count" -lt 12 ];do
   wait_count=$((wait_count+1))
   sleep .12
 done
 if [ -r /proc/"$keeper"/stat ] && [ "$(awk '{print $4":"$22}' /proc/"$keeper"/stat ||:)" = "$$:$ticks" ];then
   reap
   [ ! -d /proc/"$keeper" ] ||kill -KILL "$keeper" ||:
 fi
 status=0;wait "$keeper" ||status=$?
 echo "waiter=$status"
 sleep .12
 reap
}
trap stop_child EXIT
sleep .30
n=0
while [ -d /proc/"$keeper" ] && [ ! -s evidence/done ] && [ "$n" -lt 90 ];do n=$((n+1));sleep .23;done
trap - EXIT
stop_child
