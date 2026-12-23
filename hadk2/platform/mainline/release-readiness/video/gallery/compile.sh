#!/bin/sh
# Only the two Nemo thumbnail library sources. Never register, install or run a daemon here.
set -eu
cd /build
umask 022
ulimit -c 0
ulimit -t 22
ulimit -v 240000
export SOURCE_DATE_EPOCH=1797552000 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 MAKEFLAGS=-j1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(ls -A /dev |sort |tr '\n' ' ')" = 'null random urandom zero ' ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
[ "$(gcc -dumpmachine)" = aarch64-meego-linux-gnu ]
g++ -dumpfullversion
stock=/usr/lib64/libnemothumbnailer-qt5.so.1.0.12
output=libnemothumbnailer-qt5.so.1
sha256sum -c - <<'HASH'
964e545542967b6e1076e74e397a5659a30cfe39716cb1bf2eacef64cbef2215  /usr/lib64/libnemothumbnailer-qt5.so.1.0.12
724a91f175e8ee70f901c4b0c923615e070fdbb702592f5bc4e4a7c0b351ef0c  /usr/lib64/libQt5Gui.so.5
32e86e36441b9f02e29e2afc7545286acbd5ec51a199ced2bc77f417745bc380  /usr/lib64/libQt5Core.so.5
fed542d0a1904ad9a2631cad972d6ed7ef5f8719f764c69efbc56ce8e944a83b  /usr/lib64/libQt5DBus.so.5
615c3515351ae3e2302516c78a0e835a175e099001db14624a300adc9c96ff24  /usr/lib64/libmlite5.so.0
HASH
echo 'scope=gallery|cpu=0|jobs=1|units=2|vmem_kib=240000|caps=0|delay=2'
flags='-std=gnu++17 -O1 -fvisibility=hidden -fvisibility-inlines-hidden -fPIC -fstack-protector-strong -Wall -Wextra -Wno-deprecated-copy -Wno-unused-parameter -DQT_NO_DEBUG -DHAS_MLITE5 -DBUILD_NEMO_QML_PLUGIN_THUMBNAILER_LIB --param ggc-min-expand=20 --param ggc-min-heapsize=12000'
qt=/usr/include/qt5
for name in nemoimagemetadata nemothumbnailcache;do
 echo "compiling=$name|time=$(date -u +%T)"
 # shellcheck disable=SC2086
 g++ $flags -I. -isystem /usr/include/mlite5 -isystem "$qt" -isystem "$qt/QtGui" -isystem "$qt/QtCore" -isystem "$qt/QtDBus" \
     -isystem "$qt/QtCore/5.6.3" -isystem "$qt/QtGui/5.6.3" -c "$name.cpp" -o "$name.o"
 sleep 2
done
g++ -shared -Wl,--as-needed,-z,now,-z,relro,-z,defs,-soname,"$output" -o "$output" \
 nemoimagemetadata.o nemothumbnailcache.o -l:libmlite5.so.0 -l:libQt5Gui.so.5 -l:libQt5DBus.so.5 -l:libQt5Core.so.5
strip --strip-unneeded "$output"
readelf -h "$output"|grep 'Machine:.*AArch64'
for obj in "$stock" "$output";do
 readelf -d "$obj"|grep -E 'NEEDED|SONAME'
 readelf -d "$obj"|grep -Fq "Library soname: [$output]"
done
exports(){
 nm -D --defined-only "$1" |awk '{print $3}'|grep -E 'NemoThumbnailCache|NemoImageMetadata' |sort -u
}
exports "$stock" > from-stock
exports "$output" > from-built
[ -s from-stock ]
cmp from-stock from-built || { cat from-stock from-built;exit 64; }
echo "api=matched|names=$(wc -l < from-stock)|sha256=$(sha256sum from-stock|cut -d' ' -f1)"
