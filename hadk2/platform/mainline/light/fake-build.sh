#!/bin/sh
set -eu
cd /build
umask 022
ulimit -v 180224
ulimit -t 10
[ -z "$(ls -A /sys)" ] && [ -z "$(ls -A /home)" ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
export MAKEFLAGS=-j1 OMP_THREAD_LIMIT=1
echo 'scope=private-harness|cpu=0|jobs=1|caps=0'
compile(){
 gcc -std=gnu99 -Os -Wall -Werror -fstack-protector-strong -D_FORTIFY_SOURCE=2  -Wl,-z,relro,-z,now,--as-needed,-rpath-link,/usr/lib64:/lib64:/lib  -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include "$@" fake-ui.c  -l:libgio-2.0.so.0 -l:libgobject-2.0.so.0 -l:libglib-2.0.so.0
}
compile -fPIE -pie -o virtual-ui
sleep 1
compile -fPIC -shared -DMODULE -o virtual-state.so
