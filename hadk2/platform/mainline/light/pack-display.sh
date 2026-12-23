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
 --define 'use_source_date_epoch_as_buildtime 1' marble-display.spec
cp /build/rpm/RPMS/aarch64/adaptation-marble-mce-display-1.122.7-2.aarch64.rpm ./display.rpm
rpm -K --nosignature display.rpm
[ "$(rpm -qp --qf '%{NEVRA}' display.rpm)" = adaptation-marble-mce-display-1.122.7-2.aarch64 ]
rpm -qp --qf 'package=%{NEVRA}|%{SHA1HEADER}\n[file=%{FILENAMES}|%{FILEMODES:octal}|%{FILEDIGESTS}\n]' display.rpm
rpm -qp --requires display.rpm
[ -n "$(rpm -qp --scripts display.rpm)" ] && [ -z "$(rpm -qp --triggers display.rpm)" ] && [ -z "$(rpm -qp --filetriggers display.rpm)" ]
echo 'scriptlets=pre|triggers=0|network=isolated'
