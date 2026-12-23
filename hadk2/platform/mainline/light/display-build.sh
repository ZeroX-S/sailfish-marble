#!/bin/sh
# One translation unit, no display or sensor view.
set -eu
cd /build
umask 022
ulimit -v 209920
ulimit -t 17
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/kgsl-3d0 ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo '75952acfab7ee45073b491775511756a33e68efb854f7c6dd87eecf867200f96  /usr/lib64/mce/modules/display.so' |sha256sum -c -
echo "scope=display|cpu=0|jobs=1|caps=0|vmem_kib=$(ulimit -v)"
gcc -std=gnu99 -Os -Wall -Werror=implicit-function-declaration -fstack-protector-strong -fPIC -D_FORTIFY_SOURCE=2  -D_GNU_SOURCE -DG_DISABLE_DEPRECATED -DOSSOLOG_COMPILE -DMCE_VAR_DIR=/var/lib/mce -DMCE_RUN_DIR=/var/run/mce  -DPRG_VERSION=1.122.7 -DMCE_DEFAULT_MCE_MODULE_PATH=/usr/lib64/mce/modules '-DMCE_CONF_DIR="/etc/mce"'  -DENABLE_WAKELOCKS -DENABLE_CPU_GOVERNOR -DENABLE_HYBRIS -DENABLE_DOUBLETAP_EMULATION  -I. -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include -I/usr/include/dbus-1.0 -I/usr/lib64/dbus-1.0/include  -I/usr/include/libngf-1.0 -I/usr/include/dsme -I/usr/include/usb-moded -ffile-prefix-map=/build=/usr/src/mce  -shared -pthread -Wl,--as-needed,-z,relro,-z,now -o display.so modules/display.c  -l:libgobject-2.0.so.0 -l:libgmodule-2.0.so.0 -l:libglib-2.0.so.0 -l:libdbus-1.so.3 -l:libudev.so.1
strip --strip-unneeded display.so
for m in /usr/lib64/mce/modules/display.so display.so;do
 echo "module=$m"
 readelf -d "$m" |awk '/NEEDED/{print $NF}'
done
readelf -h display.so|grep AArch64
readelf -d display.so|grep BIND_NOW
