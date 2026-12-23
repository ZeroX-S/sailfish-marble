#!/bin/sh
# One C input. Never load the module into the build process.
set -eu
cd /build
umask 022
ulimit -c 0
ulimit -v 155648
ulimit -t 12
export SOURCE_DATE_EPOCH=1797552000 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 MAKEFLAGS=-j1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(ls -A /dev |sort|tr '\n' ' ')" = 'null random urandom zero ' ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq '^Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo 'scope=dsme-observer|jobs=1|cpu=0|units=1|vmem_kib=155648|caps=0'
stock=/usr/lib64/dsme/marble-thermal.so
echo '53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225  /usr/lib64/dsme/marble-thermal.so'|sha256sum -c -
echo '89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8  /usr/sbin/dsme-server'|sha256sum -c -
gcc -dumpfullversion
sleep 1
gcc -std=gnu11 -O2 -Wall -Wextra -Werror -fPIC -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
 -Iinclude -Imodules -shared -Wl,-z,now,-z,relro,--as-needed -o observer.so marble-thermal.c
sleep 1
readelf -h observer.so|grep 'Machine:.*AArch64'
for f in "$stock" observer.so;do
 readelf -d "$f"|grep 'NEEDED'
 nm -D --defined-only "$f"|awk '{print $3}'|sort > "$(basename "$f")-exports"
done
cmp marble-thermal.so-exports observer.so-exports
echo "exports=$(tr '\n' ',' < observer.so-exports)"
nm -D --undefined-only observer.so|awk '{print $2}' |sort > imports
cat imports
nm -D --defined-only /usr/sbin/dsme-server |awk '{print $3}' |grep -Fx endpoint_is_dsme
grep -Fxq endpoint_is_dsme imports && grep -E '^clock_gettime(@|$)' imports
if grep -E '^(system|fork|kill|timerfd|reboot|ioctl|socket|syscall|settimeofday|clock_settime)(@|$)' imports;then exit 38;fi
echo 'module_build=checked|active=0'
