set -eu
mkdir -p netmgr/socket
echo running >state
socket=$PWD/netmgr/socket/netmgr_connect_socket
systemd-socket-activate -l "$socket" /bin/false >listener.log 2>&1 &
server=$!
parent=
peer=
stop_fixture(){
 [ -z "$parent" ] || { kill -TERM "$parent" 2>/dev/null ||:;wait "$parent" ||:; }
 [ -z "$peer" ] || { kill -TERM "$peer" 2>/dev/null ||:;wait "$peer" ||:; }
 kill -TERM "$server" 2>/dev/null ||:
 wait "$server" ||:
}
trap stop_fixture EXIT
for i in $(seq 1 22);do [ ! -S "$socket" ] ||break;sleep .05;done
[ -S "$socket" ]
for pair in modem:exit modem:optional camera:term vibrator:term ims:exit gnss:exit modem:term ims:term gnss:term;do
 role=${pair%:*}
 mode=${pair#*:}
 logfile=$role-$mode.out
 sleep 10 &
 peer=$!
 sh fixture.sh "$role" "$mode" "$peer" >"$logfile" 2>&1 &
 parent=$!
 for attempt in $(seq 1 45);do
  if grep -q '^supervision=ready' "$logfile";then break;fi
  kill -0 "$parent" 2>/dev/null ||break
  sleep .05
 done
 grep -q '^supervision=ready' "$logfile" || { tail -8 "$logfile";exit 31; }
 set -- $(cat "/proc/$parent/task/$parent/children")
 [ "$#" = 1 ] && [ "$(readlink "/proc/$1/exe")" = /usr/libexec/marble-supervise/watcher ] ||exit 32
 child=$1
 awk '/^PPid:/{print "parent_pid="$2}' /proc/"$child"/status
 [ ! -s "/proc/$child/task/$child/children" ] && [ -z "$(cat "/proc/$child/task/$child/children")" ]
 [ "$(readlink "/proc/$parent/fd/9")" = "$PWD/marker" ]
 for fd in /proc/"$child"/fd/*;do
   [ "$(readlink "$fd"||:)" != "$PWD/marker" ] ||exit 39
 done
 case "$role:$mode" in
  modem:optional) expect='units=4|pidfds=8';;
  modem:*) expect='units=5|pidfds=9';;
  camera:*)expect='units=2|pidfds=2';;
  vibrator:*)expect='units=1|pidfds=1';;
  ims:*)expect='units=0|pidfds=3';;
  gnss:*)expect='units=0|pidfds=2';;
 esac
 grep -Fq "$expect|" "$logfile"
 if [ "$mode" = term ];then kill -TERM "$parent"
 else kill -TERM "$peer";wait "$peer" ||:;peer=;fi
 for attempt in $(seq 1 44);do
  [ -e "/proc/$parent" ] ||break
  sleep .04
 done
 [ ! -e "/proc/$parent" ] ||exit 33
 wait "$parent";parent=
 for attempt in $(seq 1 15);do [ -e "/proc/$child" ] ||break;sleep .05;done
 [ ! -e "/proc/$child" ] ||exit 34
 grep -Fxq "shell_stopped=$role|rc=0" "$logfile"
 if [ "$mode" = term ];then
  if grep -q 'return_to_stock=' "$logfile";then exit 35;fi
  kill -TERM "$peer";wait "$peer" ||:;peer=
 else grep -q 'supervision=end|rc=20|' "$logfile";grep -Fxq "return_to_stock=$role" "$logfile";fi
 echo "lifecycle=$pair|$expect|released=1"
done
echo 'exit_cases=passed'
