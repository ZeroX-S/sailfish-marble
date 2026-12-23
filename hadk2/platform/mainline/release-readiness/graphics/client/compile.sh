#!/bin/sh
set -eu
umask 022
cd /build
# shellcheck disable=SC3045
ulimit -v 167936
# shellcheck disable=SC3045
ulimit -t 12
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/block ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(ls /dev |sort|tr '\n' ' ')" = 'null random urandom zero ' ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
[ ! -e /run/display ] && [ ! -e /dev/kgsl-3d0 ]
echo "build=client|units=1|jobs=1|cpu=0|caps=0|gpu=absent|wayland=absent"
sha256sum -c - <<'HASHES'
ce681acdcd6426dfee6176a22e8e386bd38e593e0e72fe56d5cdc7c48dfa5c29  /usr/lib64/libwayland-client.so.0
733302559477eff145ca29dbd340ab72c492a051d71a0028d430cb901eaebb57  /usr/lib64/libEGL.so.1
b44f765bdc401e3904f1f7fde8a9c9a0ba36d7218121ac8d85b3ff340b70c94c  /usr/lib64/libGLESv2.so.2
HASHES
gcc -dumpfullversion
sleep 1
gcc -std=gnu11 -O1 -Wall -Wextra -Werror -fPIE -pie -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
 -Wl,-z,now,-z,relro,-rpath-link,/usr/lib64:/lib64:/lib -I./include wayland.c \
 -l:libwayland-client.so.0 -l:libEGL.so.1 -l:libGLESv2.so.2 -o client
readelf -h client |grep 'Machine:.*AArch64'
readelf -d client |grep NEEDED
readelf -Ws client > symbols
if grep -E 'wl_surface_interface|wl_shell_interface|xdg_shell|wl_seat_interface|wl_compositor_interface|eglSwapBuffers|eglCreateWindowSurface' symbols;then exit 45;fi
echo 'excluded=surface,shell,seat,compositor-bind,swap,visible-window'
