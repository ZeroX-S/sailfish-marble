# Test the installed unit state and readiness paths. No management commands.
echo "b79429a6f8f1995756e1b7afec615bf6770d4a61af7252b0cfebc040b497d647  $PROBE" |sha256sum -c -
install -m 755 "$PROBE" watcher
[ "$(lxc-info -n android -pH)" = 1445 ]
set -- /proc/1445/root/dev/.marble-qcril-*/netmgr/socket/netmgr_connect_socket
[ "$#" = 1 ] && [ -S "$1" ] ||exit 31
socket=$1
state=/sys/class/remoteproc/remoteproc2/state
[ "$(cat /sys/class/remoteproc/remoteproc2/name)" = modem ]
[ "$(cat "$state")" = running ]
taskset -c 0 nice -n 19 sh -c '
socket=$1
state=$2
./watcher --parent "$$" --seconds 3 --socket "$socket" --state "$state" --pid 5866 --unit marble-halium-modem.service
exit $?
' sh "$socket" "$state"
echo 'systemd_query=pass' 
