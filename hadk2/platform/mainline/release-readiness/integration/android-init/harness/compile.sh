#!/bin/sh
set -eu
umask 022
cd /build
# shellcheck disable=SC3045
ulimit -v 170000
# shellcheck disable=SC3045
ulimit -t 14
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/block ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(ls /dev |sort|tr '\n' ' ')" = 'null random urandom zero ' ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo 'build=single|cpu=0|jobs=1|caps=0|vmem_kib=170000|kmsg=absent'
gcc -dumpfullversion
set -- -std=c11 -Os -Wall -Wextra -Werror -fstack-protector-strong -D_FORTIFY_SOURCE=2 -Wl,-z,now,-z,relro
sleep 1
gcc "$@" -static -s dispatch.c -o dispatch
readelf -h dispatch |grep 'Machine:.*AArch64'
if readelf -l dispatch |grep -F INTERP;then exit 43;fi
if readelf -d dispatch |grep -F NEEDED;then exit 44;fi
./dispatch --self-test
rc=0; ./dispatch > /run/refuse 2>&1 ||rc=$?
[ "$rc" = 56 ]
echo "private_pid_gate=refused|static=1|units=1|size=$(wc -c < dispatch)"
sha256sum dispatch
