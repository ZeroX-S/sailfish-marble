#!/bin/sh
# Small userspace rebuild, static controls only. This script never starts MCE.
set -eu
cd /build
umask 022
ulimit -t 22
ulimit -v 220000
export SOURCE_DATE_EPOCH=1797552000 OMP_NUM_THREADS=1 MAKEFLAGS=-j1 RPM_BUILD_NCPUS=1 ZSTD_NBTHREADS=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo 'scope=native-mce|cpu=0|net=lo|caps=0|input=none'
gcc -dumpfullversion
echo '0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  /usr/libexec/marble-official/mce/mce'|sha256sum -c -
build(){
 gcc -std=gnu99 -Os -Wall -Werror=implicit-function-declaration -fstack-protector-strong -fPIE -D_FORTIFY_SOURCE=2 \
  -D_GNU_SOURCE -DG_DISABLE_DEPRECATED -DOSSOLOG_COMPILE -DMCE_VAR_DIR=/var/lib/mce -DMCE_RUN_DIR=/var/run/mce \
  -DPRG_VERSION=1.122.7 -DMCE_DEFAULT_MCE_MODULE_PATH=/usr/lib64/mce/modules '-DMCE_CONF_DIR="/etc/mce"' \
  -DENABLE_WAKELOCKS -DENABLE_CPU_GOVERNOR -DENABLE_HYBRIS -DENABLE_DOUBLETAP_EMULATION \
  -I. -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include -I/usr/include/dbus-1.0 -I/usr/lib64/dbus-1.0/include \
  -I/usr/include/libngf-1.0 -I/usr/include/dsme -I/usr/include/usb-moded -ffile-prefix-map=/build=/usr/src/mce "$@"
}
# One translation unit at a time. Do not use -pipe or LTO. Record all
# diagnostics, including any failing unit, before the temporary view goes away.
: >/run/build.log
trap 'rc=$?; if [ "$rc" != 0 ];then cat /run/build.log;fi; exit "$rc"' EXIT
echo "paced_build=begin|jobs=1|gap_seconds=1|vmem_kib=$(ulimit -v)|time=$(date -u +%T)"
set --
while IFS= read -r unit;do
  case "$unit" in *.c) ;; *) exit 61;; esac
  obj=${unit%.c}.o
  test ! -e "$obj"
  build -pthread -c "$unit" -o "$obj" >>/run/build.log 2>&1
  set -- "$@" "$obj"
  echo "unit=$#|file=$unit|time=$(date -u +%T)"
  sleep 1
done < core.lst
[ "$#" = 31 ]
build -pie -rdynamic -Wl,--as-needed,-z,relro,-z,now,-rpath-link,/usr/lib64:/lib64:/lib \
 "$@" -l:libgio-2.0.so.0 -l:libgmodule-2.0.so.0 -l:libgobject-2.0.so.0 -l:libglib-2.0.so.0 \
 -l:libdbus-1.so.3 -l:libdsme.so.0 -l:libiphb.so.0 -l:libsystemd.so.0 -l:libngf0-0.24.so.0 \
 -l:libthermalmanager_dbus_if.so.0 -ldl -lm -pthread -o mce-private >> /run/build.log 2>&1
echo "warnings=$(grep -c 'warning:' /run/build.log||:)"
cat /run/build.log
: >/run/build.log
strip --strip-unneeded mce-private
for file in /usr/libexec/marble-official/mce/mce mce-private;do
 readelf -d "$file" |awk '/NEEDED/{print $NF}' |sort > /run/libs
 if [ -e /run/needed ];then cmp /run/needed /run/libs || { cat /run/needed /run/libs;exit 41; }
 else cp /run/libs /run/needed;fi
done
readelf -d mce-private |grep BIND_NOW
readelf -h mce-private |grep AArch64
for unit in touch-check multitouch;do
 sleep 1
 build -ffunction-sections -fdata-sections -c "$unit.c" -o "$unit.test.o" >>/run/build.log 2>&1
done
sleep 1
build -Wl,--gc-sections touch-check.test.o multitouch.test.o -l:libglib-2.0.so.0 -o test-scale >>/run/build.log 2>&1
cat /run/build.log
echo "paced_build=end|time=$(date -u +%T)"
./test-scale
echo 'mce_guard=compiled|deps=identical|touch_scale_cases=12'
