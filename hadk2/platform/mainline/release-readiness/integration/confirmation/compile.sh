#!/bin/sh
set -eu
cd /build
# shellcheck disable=SC3045
ulimit -t 8
# shellcheck disable=SC3045
ulimit -v 155648
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ] ||exit 51
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
[ ! -e /usr/libexec/marble-official/ab ] && [ ! -e /dev/block ]
echo "scope=tmpfs|cpu=0|jobs=1|units=1|vmem_kib=155648|caps=0|slot_binary=absent"
gcc -dumpfullversion
sleep 1
gcc -O0 -Wall -Wextra -Werror -fPIE -pie -fstack-protector-strong -Wl,-z,now,-z,relro condition.c -o condition -ldl
readelf -h condition |grep 'Machine:.*AArch64'
readelf -d condition |grep NEEDED
echo "deaf8edff81c6476f82c3b58fc477a1c46a6bf8409a805436d39f3effaee3a5b  /usr/lib/systemd/libsystemd-shared-238.so" | sha256sum -c -
printf '[Unit]\nConditionPathExists=/\n' | ./condition
printf '[Unit]\nConditionPathExists=!/\n' | ./condition
