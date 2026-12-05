#!/bin/sh
set -eu

# The radio service's unshare parent owns one private namespace init.
parent=${1:?pass the marble-radio-hal unshare PID}
case "$parent" in ''|*[!0-9]*|0|1) exit 2 ;; esac
runtime=/run/marble-p3-hal
test -f "$runtime/endpoints-ready"
init=
# The matched kernel omits /proc/PID/task/PID/children.
for status in /proc/[0-9]*/status; do
    if awk -v p="$parent" '$1 == "PPid:" {parent=$2} $1 == "NSpid:" {child=$NF}
            END {exit !(parent == p && child == 1)}' "$status" 2>/dev/null; then
        [ -z "$init" ] || exit 2
        init=${status#/proc/}
        init=${init%/status}
    fi
done
[ -n "$init" ]
tr '\000' '\n' < "/proc/$init/cmdline" | grep -Fxq /usr/libexec/marble-modem/run-hal
test -d "/proc/$init/root$runtime/android/dev/socket"
test -c "/proc/$init/root$runtime/android/dev/vndbinder"
test -S "$runtime/socket/property_service"
test ! -e "$runtime/socket/ims_datad"
test ! -L "$runtime/socket/ims_datad"
test "$(findmnt -n -o FSTYPE -T "$runtime/data")" = tmpfs
for attempt in 1 2 3 4 5 6 7 8 9 10; do
    [ ! -S "$runtime/socket/netmgr/netmgr_connect_socket" ] || break
    sleep 1
done
test -S "$runtime/socket/netmgr/netmgr_connect_socket"
install -d -m 0770 -o 1001 -g 1001 "$runtime/data/vendor/imslogs"

helper=/usr/libexec/marble-volte-v1/enter-ims
data=
rtp=
cleanup() {
    [ -z "$data" ] || kill "$data" 2>/dev/null || :
    [ -z "$rtp" ] || kill "$rtp" 2>/dev/null || :
    [ ! -S "$runtime/socket/ims_datad" ] ||
        [ "$(stat -c '%u:%g:%a' "$runtime/socket/ims_datad")" != 1000:1001:660 ] ||
        rm -f "$runtime/socket/ims_datad"
}
trap cleanup 0
trap 'exit 0' HUP INT TERM
nsenter -t "$init" -m -p -- "$helper" data &
data=$!
for attempt in 1 2 3 4 5; do
    [ ! -S "$runtime/socket/ims_datad" ] || break
    kill -0 "$data"
    sleep 1
done
test -S "$runtime/socket/ims_datad"
nsenter -t "$init" -m -p -- "$helper" rtp &
rtp=$!
while kill -0 "$data" && kill -0 "$rtp"; do sleep 2; done
exit 1
