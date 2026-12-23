#!/bin/sh
export COPYFILE_DISABLE=1
# Offline, private ARM64 packaging with the verified guide RPM tool set.
set -eu
cd /build
umask 022
ulimit -v 196608
ulimit -t 15
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 RPM_BUILD_NCPUS=1 ZSTD_NBTHREADS=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ] ||exit 41
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
[ ! -e /usr/bin/gcc ] ||exit 44
echo "scope=packaging|cpu=0|caps=0|jobs=1|compiler=0|vmem_kib=$(ulimit -v)"
sha256sum libnemothumbnailer-qt5.so.1 LICENSE.BSD
sleep 1
rpmbuild -bb --define '_topdir /build/pack' --define '_sourcedir /build' \
 --define '_buildhost marble-native' --define '_binary_payload w6.zstdio' \
 --define '_smp_build_ncpus 1' --define 'clamp_mtime_to_source_date_epoch 1' \
 --define 'use_source_date_epoch_as_buildtime 1' gallery-preview.spec
pkg=adaptation-marble-gallery-preview-1.0.12-1.aarch64
cp "/build/pack/RPMS/aarch64/$pkg.rpm" "$pkg.rpm"
rpm -K --nosignature "$pkg.rpm"
[ "$(rpm -qp --qf '%{NEVRA}' "$pkg.rpm")" = "$pkg" ]
rpm -qp --qf 'package=%{NEVRA}|%{SHA1HEADER}\n[%{FILENAMES}|%{FILEMODES:octal}|%{FILEDIGESTS}\n]' "$pkg.rpm"
rpm -qp --requires "$pkg.rpm"
[ -z "$(rpm -qp --triggers "$pkg.rpm")" ] && [ -z "$(rpm -qp --scripts "$pkg.rpm")" ] ||exit 52
if rpm -qp --provides "$pkg.rpm"|grep -v '^adaptation-marble-gallery-preview';then exit 53;fi
echo 'private_package=verified|scripts=0|triggers=0|system_provider=0'
