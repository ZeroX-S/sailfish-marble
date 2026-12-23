view_pid=
wait_view(){
 if [ -n "$view_pid" ];then
  view_rc=0
  wait "$view_pid" ||view_rc=$?
  view_pid=
  cat "$w/inner.log"
  [ "$view_rc" = 0 ] && [ ! -e "$w/view/usr" ] ||return 1
 fi
}
start_view(){
 (
   cd "$w"
   exec "$bb" timeout -k 2 17 taskset -c 0 nice -n 19 unshare --mount --propagation private --ipc --pid --fork --kill-child sh ./outer.sh
 ) >"$w/inner.log" 2>&1 &
 view_pid=$!
 ok=0
 for n in $(seq 1 65);do
  if [ -e "$w/activate.log" ] && grep -Fxq relay_ready=1 "$w/activate.log";then ok=1;break;fi
  kill -0 "$view_pid" 2>/dev/null ||break
  sleep .08
 done
 [ "$ok" = 1 ]
 [ ! -e "$w/reading" ]
 echo "relay_connected=1|uptime=$(cut -d' ' -f1 /proc/uptime)"
}
