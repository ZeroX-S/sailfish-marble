#!/bin/sh
set -eu
cd /build
umask 077
ulimit -c 0
ulimit -t 24
ulimit -v 264192
export SOURCE_DATE_EPOCH=1797552000 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 MAKEFLAGS=-j1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo 'build=keyboard|jobs=1|units=1|cpu=0|caps=0|network=lo|private=1'
gcc -dumpfullversion
sleep 1
q=/usr/include/qt5
g++ -Os -std=c++14 -g0 -Wall -Wextra -Werror -Wno-deprecated-copy -D_FORTIFY_SOURCE=2 -fPIC -pie -fstack-protector-strong \
 --param ggc-min-expand=20 --param ggc-min-heapsize=13000 \
 -I$q -I$q/QtCore -I$q/QtGui -I$q/QtQml -I$q/QtNetwork \
 -Wl,-z,now,-z,relro,-rpath-link,/usr/lib64:/lib64:/lib -o editor fixture.cpp \
 -l:libQt5Qml.so.5 -l:libQt5Gui.so.5 -l:libQt5Core.so.5
readelf -h editor |grep 'Machine:.*AArch64'
readelf -d editor |grep -E 'NEEDED|BIND_NOW'
