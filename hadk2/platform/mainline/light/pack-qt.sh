#!/bin/sh
export COPYFILE_DISABLE=1
# RPM only, with an empty /sys and no compiler. One core and serial RPM jobs.
set -eu
cd /build
umask 022
ulimit -v 196608
ulimit -t 12
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 RPM_BUILD_NCPUS=1 ZSTD_NBTHREADS=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ] ||exit 41
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
[ ! -e /usr/bin/gcc ] ||exit 44
echo "scope=packaging|cpu=0|caps=0|jobs=1|compiler=0|vmem_kib=$(ulimit -v)"
sha256sum -c - <<'PINS'
a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d  mce-private
5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96  libalssensor-qt5.so
b9c2ec3a7350d16e16a192ec6c0ffdf32bd6fb86de4f4132314e7d468100a560  libqtsensors_sensorfw.so
dca82df074c688de4608924c4ce40ec0a6411296f1feab0f0f156f8f13fe40fe  95-marble-als.conf
ed017cf696473348f484c9fb6e67fdbe26d6c3a33de575b3a5352c01328e604b  99-marble-light.conf
PINS

for task in backend channel channels;do
 case "$task" in
 backend) spec=qt-backend.spec;pkg=qt5-qtsensors-plugin-sensorfw-5.6.3+git4-1.6.6.jolla.marble1.aarch64;;
 channel) spec=light-policy.spec;pkg=adaptation-marble-sensorfw-als-0.15.3-4.aarch64;;
 channels) spec=board-sensors.spec;pkg=adaptation-marble-sensor-inventory-0.1-2.aarch64;;
 esac
 sleep 1
 rpmbuild -bb --define "_topdir /build/rpm-$task" --define '_sourcedir /build' \
  --define 'als_revision 4' --define 'sensors_revision 0.1-56' --define 'board_revision 0.1-19' --define 'hadk2 0' \
  --define '_buildhost marble-native' --define '_binary_payload w6.zstdio' --define '_smp_build_ncpus 1' \
  --define 'clamp_mtime_to_source_date_epoch 1' --define 'use_source_date_epoch_as_buildtime 1' "$spec" >/run/build 2>&1 || { tail -24 /run/build; exit 9; }
 cp "/build/rpm-$task/RPMS/aarch64/$pkg.rpm" "$task.rpm"
 rpm -K --nosignature "$task.rpm"
 [ "$(rpm -qp --qf '%{NEVRA}' "$task.rpm")" = "$pkg" ]
 rpm -qp --qf 'package=%{NEVRA}|%{SHA1HEADER}\n[%{FILENAMES}|%{FILEMODES:octal}|%{FILEDIGESTS}\n]' "$task.rpm"
 rpm -qp --requires "$task.rpm"
 [ -z "$(rpm -qp --triggers "$task.rpm")" ] && [ -z "$(rpm -qp --filetriggers "$task.rpm")" ]
 [ "$(rpm -qp --qf '%{POSTIN}|%{PREUN}|%{POSTUN}|%{POSTTRANS}' "$task.rpm")" = '(none)|(none)|(none)|(none)' ]
done
