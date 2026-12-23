#!/bin/sh
set -eu
cd /build
ulimit -t 12
ulimit -v 180224
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ] ||exit 51
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo "scope=tmpfs|client=one-als|cpu=0|jobs=1|vmem_kib=$(ulimit -v)"
gcc -dumpfullversion
gcc -O1 -Wall -Wextra -Werror -fPIE -pie -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
 -Wl,-z,now,-z,relro,-rpath-link,/usr/lib64:/lib64:/lib \
 -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include als-session.c \
 -l:libgio-2.0.so.0 -l:libgobject-2.0.so.0 -l:libglib-2.0.so.0 -o als-session
readelf -h als-session|grep 'Machine:.*AArch64'
readelf -d als-session|grep BIND_NOW
readelf -d als-session|grep NEEDED
