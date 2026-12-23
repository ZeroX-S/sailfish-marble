#!/bin/sh
# Exactly one translation unit. This program can only exercise a memory model.
set -eu
cd /build
# shellcheck disable=SC3045
ulimit -v 155648
# shellcheck disable=SC3045
ulimit -t 10
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/block ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(ls /dev |sort|tr '\n' ' ')" = 'null random urandom zero ' ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo "scope=display-rate-model|jobs=1|cpu=0|units=1|vmem_kib=155648|caps=0|device_nodes=4"
gcc -dumpfullversion
sleep 1
gcc -O0 -Wall -Wextra -Werror -Wno-unused-parameter -Wno-sign-compare -fPIE -pie \
  -fstack-protector-strong -Wl,-z,now,-z,relro test.c -o rate-test
readelf -h rate-test |grep 'Machine:.*AArch64'
readelf -d rate-test |grep NEEDED
readelf -Ws rate-test > symbols
awk '$7=="UND" && NF>7 {split($8,x,"@");print x[1]}' symbols |sort -u > imported
cat imported
if grep -Ev '^(__assert_fail|__stack_chk_fail|__stack_chk_guard|__libc_start_main|__errno_location|__cxa_finalize|_ITM_deregisterTMCloneTable|_ITM_registerTMCloneTable|__gmon_start__|memset|memcpy|memcmp|strcmp|snprintf|strlen|strstr|puts|printf|abort)$' imported;then exit 31;fi
objdump -d rate-test > code
if grep -E '[[:space:]](smc|hvc|svc)[[:space:]]' code;then exit 32;fi
echo 'binary=checked|direct_privileged_calls=0|device_access_imports=0'
for n in 1 2;do
 echo "pass=$n"
 ./rate-test
 sleep 1
done
