#!/bin/sh
# Runs as the transaction's private PID 1. This parent does not enter the
# production sensor queue. Only the separate unprivileged helper needs QRTR.
set -eu
[ "$$" = 1 ]
case "$PWD" in /run/marble-als-live.????????) ;;*)exit 12;;esac
bb=/usr/libexec/marble-official/busybox
base=$PWD
chmod 711 "$base" lib
chmod 755 als-worker lib/* light-reader
chmod 644 libqtsensors_sensorfw.so
mkdir -m 700 io
systemd-socket-activate -a --inetd -l "$base/io/light.sock" \
 "$bb" setuidgid defaultuser /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LANG=C \
 LD_LIBRARY_PATH="$base/lib" MARBLE_ALS_TRACE=1 "$base/als-worker" > activate.log 2>&1 &
server=$!
trap 'rc=$?; if [ "$rc" -ne 0 ];then tail -42 activate.log;fi; exit "$rc"' EXIT
for i in $(seq 1 30);do
 [ ! -S "$base/io/light.sock" ] ||break
 sleep .05
done
kill -0 "$server"
[ -S "$base/io/light.sock" ]
chmod 600 "$base/io/light.sock"
echo "listener=$server|mode=$(stat -c %a "$base/io/light.sock")"
for mode in missing stock patched absent prior both;do
 echo "case=$mode"
 before=$(wc -l < activate.log)
 "$bb" timeout -k 2 14 unshare --mount --propagation private --net --ipc --pid --fork --kill-child sh ./view.sh "$mode"
 [ ! -e view/usr ] ||exit 31
 sleep .25
 tail -n "+$((before+1))" activate.log |head -36
 echo "endcase=$mode"
done
kill -TERM "$server"
wait "$server" || :
echo 'private_view=complete|system_bus_used=0|fixture_input=0'

