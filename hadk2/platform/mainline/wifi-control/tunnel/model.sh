#!/bin/sh
# Native single-job build in a dedicated CPU0 RAM sandbox. No real network.
set -eu
cd /build
ulimit -v 170000
ulimit -t 15
ulimit -c 0
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo 'model=resolver|cpu=0|jobs=1|units=1|tmpfs=1|network=isolated'
echo '30b9ca57eb20732955975dc693e13ed868e6155a68fc3bddd4e3af228a5f53fd  /usr/lib64/libglib-2.0.so.0'|sha256sum -c -
sleep 1
gcc -O1 -Wall -Wextra -Werror -Wno-unused-parameter -fstack-protector-strong -Wl,-z,now,-z,relro \
 -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include -fPIE -pie trial.c -l:libglib-2.0.so.0 -o trial
readelf -h trial|grep 'Machine:.*AArch64'
./trial
