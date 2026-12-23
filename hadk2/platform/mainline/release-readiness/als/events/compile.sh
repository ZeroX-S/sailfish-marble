#!/bin/sh
export COPYFILE_DISABLE=1
# Isolated ARM64 SFOS build only. The tool view has no sockets or sensor inputs.
set -eu
cd /build
umask 022
ulimit -t 35
ulimit -v 262144
export SOURCE_DATE_EPOCH=1797552000 OMP_NUM_THREADS=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo "scope=tmpfs|cpu=0|net=lo|caps=0|sysfs=0|system_bus=0|vmem_kib=$(ulimit -v)"
[ "$(gcc -dumpmachine)" = aarch64-meego-linux-gnu ]
g++ -dumpfullversion
sha256sum -c - <<'HASH'
c70338f803a49e6fdf2c3fb245d93f79f98330ba821751d7c03b9708bb7dcae3  /usr/lib64/libsensorfw-qt5.so.0
c74c5b4759dc8091dc1004bd66fb72b543bce37a44c9b27da64a43efe71f3aba  /usr/lib64/libsensordatatypes-qt5.so.1
32e86e36441b9f02e29e2afc7545286acbd5ec51a199ced2bc77f417745bc380  /usr/lib64/libQt5Core.so.5
fed542d0a1904ad9a2631cad972d6ed7ef5f8719f764c69efbc56ce8e944a83b  /usr/lib64/libQt5DBus.so.5
59cf590594398437ac004f5304d3e120c24641e2d8429f676c96aea0101e5aa4  /usr/lib64/libQt5Sensors.so.5
c7cc10fc17cee07d3fe0895aaaf552dff48a771724250e646f26f6b71e3c12fb  /usr/lib64/libQt5Network.so.5
0538b6a5dc77da190d7081f5ea9fdb71c413cfaa392821945434fb278d199a82  /usr/lib64/libsensorclient-qt5.so.1
a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820  /usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so
HASH
q=/usr/include/qt5
inc="-I$q -I$q/QtCore -I$q/QtDBus -I$q/QtNetwork -I$q/QtSensors -I. -Icore -Iinclude -Idatatypes -Iqt-api"
flags='-Os -ffile-prefix-map=/build=/usr/src/marble-light -Wall -Wextra -fstack-protector-strong -D_FORTIFY_SOURCE=2 -Wl,-z,defs,-z,relro,-z,now -Wl,--as-needed -Wl,-rpath-link,/usr/lib64:/lib64:/lib'
trap 'status=$?;if [ "$status" -ne 0 ];then grep -E "error:|out of memory|undefined reference" /run/report |head -14;tail -12 /run/report;fi;exit "$status"' EXIT
# shellcheck disable=SC2086
{
 gcc $flags -Werror -fPIE -pie -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include sensor.c -Llib -l:libssc.so.1 -Wl,-rpath-link,/build/lib -l:libgio-2.0.so.0 -l:libgobject-2.0.so.0 -l:libglib-2.0.so.0 -lm -o als-worker
 /usr/lib64/qt5/bin/moc -DQT_NO_DEBUG -DSENSORFW_MCE_WATCHER -DQT_PLUGIN $inc marblelight.h -o moc.cpp
 g++ $flags -std=gnu++11 -DQT_NO_DEBUG -DQT_PLUGIN -DSENSORFW_MCE_WATCHER -fPIC -shared $inc marblelight.cpp moc.cpp \
  -l:libsensorfw-qt5.so.0 -l:libsensordatatypes-qt5.so.1 -l:libQt5Network.so.5 -l:libQt5DBus.so.5 -l:libQt5Core.so.5 -o libmarblealsadaptor-qt5.so
 g++ $flags -std=gnu++11 -fPIC -pie -DQT_NO_DEBUG $inc read.cpp -l:libQt5Sensors.so.5 -l:libQt5Core.so.5 -o light-reader
 plugin=sensors/alssensor
 for h in alssensor alssensor_a alsplugin;do
   /usr/lib64/qt5/bin/moc -DQT_NO_DEBUG -DQT_PLUGIN $inc -I"$plugin" "$plugin/$h.h" -o "moc_$h.cpp"
 done
 printf '#include "%s"\n' "$plugin"/*.cpp moc_*.cpp > channel.cpp
 g++ $flags -std=gnu++11 -fPIC -shared -DQT_NO_DEBUG -DQT_PLUGIN $inc -I"$plugin" -I"$PWD" channel.cpp \
   -l:libsensorfw-qt5.so.0 -l:libsensordatatypes-qt5.so.1 -l:libQt5DBus.so.5 -l:libQt5Core.so.5 -o libalssensor-qt5.so
 # Compile all twelve backends and the unchanged registration metadata.
 for src in qt/*.cpp qt/.moc/moc_*.cpp;do
   case "$src" in
    qt/main.cpp|qt/sensorfw*sensorbase.cpp) group=1;;
    qt/.moc/*) group=2;;
    qt/sensorfw[a-l]*) group=3;;
    *) group=4;;
   esac
   printf '#include "%s"\n' "$src" >> "qt$group.cpp"
 done
 [ "$(cat qt[1234].cpp|wc -l)" -eq 27 ]
 g++ $flags -std=gnu++11 -fno-exceptions -fPIC -shared -DQT_NO_DEBUG -DQT_PLUGIN $inc -Iqt -Iqt/.moc --param ggc-min-expand=20 --param ggc-min-heapsize=12000 qt[1234].cpp \
  -l:libsensorclient-qt5.so.1 -l:libsensordatatypes-qt5.so.1 -l:libQt5Sensors.so.5 -l:libQt5DBus.so.5 -l:libQt5Core.so.5 -o libqtsensors_sensorfw.so
} > /run/report 2>&1
echo "compiler_warnings=$(grep -c 'warning:' /run/report || :)"
grep 'warning:' /run/report|sort -u|head -18 || :
for bin in als-worker light-reader libmarblealsadaptor-qt5.so libqtsensors_sensorfw.so libalssensor-qt5.so;do
 strip --strip-unneeded "$bin"
 readelf -h "$bin"|grep 'Machine:.*AArch64'
 readelf -d "$bin"|grep BIND_NOW
 if readelf -d "$bin"|grep -E 'RUNPATH|RPATH';then exit 41;fi
 echo "component=$bin"
 readelf -d "$bin"|grep NEEDED
done
for f in /usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so libqtsensors_sensorfw.so;do
 readelf -d "$f" |awk '/NEEDED/{print $NF}'|sort > /run/libs
 if [ -f /run/needed ];then
  # The signed client has no stack-check symbols. Keep the stronger
  # compilation options. Confirm the extra loader and its symbol at link time.
  echo '[ld-linux-aarch64.so.1]' >>/run/needed
  sort /run/needed |cmp - /run/libs
  readelf -Ws "$f"|grep -E 'UND.*__stack_chk_guard'|head -1 > /run/guard
  [ -s /run/guard ]; cat /run/guard
  readelf -Ws /lib/ld-linux-aarch64.so.1|grep -E 'GLOBAL.*__stack_chk_guard' |head -1 >/run/provider
  [ -s /run/provider ];cat /run/provider
 else cp /run/libs /run/needed;fi
done
echo 'native_als=compiled|client_needed=original-plus-stack-guard-loader'

sha256sum -c - <<'PINS'
5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96  libalssensor-qt5.so
b9c2ec3a7350d16e16a192ec6c0ffdf32bd6fb86de4f4132314e7d468100a560  libqtsensors_sensorfw.so
dca82df074c688de4608924c4ce40ec0a6411296f1feab0f0f156f8f13fe40fe  95-marble-als.conf
PINS
for tag in current hadk2;do
 case "$tag" in
  current) ver=2;sensors=0.1-56;abi=0;;
  hadk2) ver=2.hadk2.5;sensors=0.1-56.hadk2.2;abi=1;;
 esac
 rpmbuild -bb --define "_topdir /build/rpm-$tag" --define '_sourcedir /build' \
   --define "als_revision $ver" --define "sensors_revision $sensors" --define "hadk2 $abi" \
   --define '_buildhost marble-native' --define '_binary_payload w6.zstdio' \
   --define '_smp_build_ncpus 1' --define 'clamp_mtime_to_source_date_epoch 1' \
   --define 'use_source_date_epoch_as_buildtime 1' light.spec >/run/pack 2>&1 || { tail -20 /run/pack;exit 51; }
 cp "/build/rpm-$tag/RPMS/aarch64/adaptation-marble-sensorfw-als-0.15.3-$ver.aarch64.rpm" "$tag.rpm"
 rpm -K --nosignature "$tag.rpm"
 rpm -qp --qf 'package=%{NEVRA}|%{SHA1HEADER}\n' "$tag.rpm"
 rpm -qlp "$tag.rpm"
 rpm -qp --requires "$tag.rpm"|grep -E '(sensor|kernel-uname-r)'
 [ -z "$(rpm -qp --triggers "$tag.rpm")" ]
done
