#!/bin/sh
export COPYFILE_DISABLE=1
set -eu
cd /build
umask 022
ulimit -t 10
ulimit -v 160000
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
[ ! -e /usr/bin/gcc ]
echo 'package_only=1|jobs=1|cpu=0|caps=0|gcc=absent'
rpmbuild -bb --define '_topdir /build/rpm' --define '_sourcedir /build' \
 --define '_buildhost marble-native' --define '_binary_payload w6.zstdio' \
 --define '_smp_build_ncpus 1' --define 'clamp_mtime_to_source_date_epoch 1' \
 --define 'use_source_date_epoch_as_buildtime 1' supervision.spec
cp /build/rpm/RPMS/aarch64/adaptation-marble-service-watch-0.1-1.aarch64.rpm ./watch.rpm
rpm -K --nosignature watch.rpm
[ "$(rpm -qp --qf '%{NEVRA}' watch.rpm)" = adaptation-marble-service-watch-0.1-1.aarch64 ]
rpm -qp --qf 'package=%{NEVRA}|%{SHA1HEADER}\n[file=%{FILENAMES}|%{FILEMODES:octal}|%{FILEDIGESTS}\n]' watch.rpm
rpm -qp --requires watch.rpm
[ -z "$(rpm -qp --scripts watch.rpm)" ] && [ -z "$(rpm -qp --triggers watch.rpm)" ] && [ -z "$(rpm -qp --filetriggers watch.rpm)" ]
echo 'scriptlets=0|triggers=0|network=isolated'
