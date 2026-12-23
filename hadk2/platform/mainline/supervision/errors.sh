# Only the children and sockets started by this short transaction are shut down.
echo "b79429a6f8f1995756e1b7afec615bf6770d4a61af7252b0cfebc040b497d647  $PROBE" |sha256sum -c -
install -m 755 "$PROBE" watcher
cat >checks <<'TEST'
set -eu
w=$PWD
case "$w" in /run/mbl-sup.????????) ;;*)exit 3;;esac
unit=marble-supervise-check-${w##*.}.service
[ "$(systemctl show "$unit" -p LoadState --value)" = not-found ]
expect(){
 code=$1;shift
 rc=0
 ./watcher --parent "$$" --seconds 4 "$@" ||rc=$?
 echo "expected=$code|rc=$rc"
 [ "$rc" = "$code" ]
}
shell=$$
expect 9 --unit invalid
expect 8 --pid 0
expect 8 --pid 4194304
expect 24 --unit "$unit"
sleep 1 &
peer=$!
expect 20 --pid "$peer"
wait "$peer"
sleep 7 &
hold=$!
echo running > state
( sleep .4;echo offline >state ) &
lose=$!
expect 21 --pid "$hold" --state "$w/state"
wait "$lose"
systemd-socket-activate -l "$w/listener" /bin/false >listener.log 2>&1 &
agent=$!
trap 'if [ -n "$agent" ];then kill -TERM "$agent" 2>/dev/null ||:;fi' EXIT
for i in $(seq 1 16);do [ ! -S listener ] ||break;sleep .05;done
[ -S listener ]
(sleep .4;rm -f "$w/listener") &
withdraw=$!
expect 22 --pid "$hold" --socket "$w/listener"
wait "$withdraw"
kill -TERM "$agent"
wait "$agent" ||:
agent=
wait "$hold"
# No user service or radio involved. A short sleep exits by itself.
systemd-run --quiet --collect --unit="$unit" --property=RuntimeMaxSec=4s --property=NoNewPrivileges=yes /bin/sleep 1.4
systemctl is-active --quiet "$unit"
expect 20 --unit "$unit"
for i in $(seq 1 20);do
 [ "$(systemctl show "$unit" -p LoadState --value)" != not-found ] ||break
 sleep .08
done
[ "$(systemctl show "$unit" -p LoadState --value)" = not-found ]
echo 'transient=collected'
./watcher --parent "$shell" --seconds 1 --unit marble-halium-modem.service --pid "$shell" --pid "$shell" 
echo 'watch_tests=passed'
TEST
"$bb" timeout -k 2 23 taskset -c 0 nice -n 19 sh checks
