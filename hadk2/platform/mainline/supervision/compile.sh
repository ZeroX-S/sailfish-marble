#!/bin/sh
set -eu
cd /build
ulimit -v 155648
ulimit -t 10
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /sys)" ] && [ -z "$(ls -A /home)" ] && [ ! -e /run/dbus/system_bus_socket ] 
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo 'scope=supervisor|cpu=0|jobs=1|caps=0|bus=absent'
echo 'd614b8487267af36491beae84fa9a3e6b31de0fe1b33e248e9f7a72db67f9c9d  /usr/lib64/libsystemd.so.0'|sha256sum -c -
gcc -std=gnu11 -Os -Wall -Werror -Wextra -fPIE -pie -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
 -Wl,-z,now,-z,relro,-rpath-link,/usr/lib64:/lib64:/lib watch.c -l:libsystemd.so.0 -o watcher
readelf -h watcher |grep 'Machine:.*AArch64'
readelf -d watcher |grep -E 'BIND_NOW|NEEDED'
