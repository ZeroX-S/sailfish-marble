#!/bin/sh
set -eu
cd /build
umask 077
ulimit -c 0
ulimit -t 12
ulimit -v 165000
export SOURCE_DATE_EPOCH=1797552000 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 MAKEFLAGS=-j1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo 'build=application|jobs=1|units=1|cpu=0|caps=0|network=lo|private=1'
gcc -dumpfullversion
sleep 1
gcc -Os -g0 -Wall -Werror -D_FORTIFY_SOURCE=2 -fPIE -pie -fstack-protector-strong \
 -I/usr/include/libsoup-3.0 -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include \
 -Wl,-z,now,-z,relro,-rpath-link,/usr/lib64:/lib64:/lib -o session session.c \
 -l:libsoup-3.0.so.0 -l:libgio-2.0.so.0 -l:libglib-2.0.so.0 -l:libgobject-2.0.so.0
sha256sum /usr/lib64/libsoup-3.0.so.0
readelf -h session |grep 'Machine:.*AArch64'
readelf -d session |grep -E 'NEEDED|BIND_NOW'
