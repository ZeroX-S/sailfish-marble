#!/bin/sh
set -eu
cd /build
ulimit -v 156000
ulimit -t 15
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /sys)" ] && [ -z "$(ls -A /home)" ] && [ ! -e /selected ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo 'scope=sfos-private|cpu=0|jobs=1|caps=0|bus=absent'
echo '785ea9b924bff66a07cc89da74c77a4c8c9f3d1fbdbf25bdf560cc433e35a2ac  /usr/lib64/libcrypto.so.3'|sha256sum -c -
gcc -std=gnu11 -Os -Wall -Werror -Wextra -fPIE -pie -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
 -Wl,-z,now,-z,relro,-rpath-link,/usr/lib64:/lib64:/lib scan.c -l:libcrypto.so.3 -o snapshot
readelf -h snapshot |grep 'Machine:.*AArch64'
readelf -d snapshot |grep -E 'BIND_NOW|NEEDED'
./snapshot --test
rc=0
./snapshot --installed-private-root > /run/check 2>/run/error ||rc=$?
[ "$rc" = 53 ] && [ ! -s /run/check ] ||exit 51
echo "refuse_unrelated_root=1"
sha256sum snapshot
