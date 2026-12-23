#!/bin/sh
export COPYFILE_DISABLE=1
set -eu
cd /build
umask 022
ulimit -t 12
ulimit -v 160000
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 RPM_BUILD_NCPUS=1 ZSTD_NBTHREADS=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
[ ! -e /usr/bin/gcc ] ||exit 11
echo "scope=packaging|cpu=0|caps=0|jobs=1|compiler=0|vmem_kib=$(ulimit -v)"
(cd policy; sha256sum -c SHA256SUMS > ../before)
sleep 1
rpmbuild -bb --define '_topdir /build/rpm' --define '_sourcedir /build' \
 --define '_buildhost marble-native' --define '_binary_payload w6.zstdio' \
 --define '_smp_build_ncpus 1' --define 'clamp_mtime_to_source_date_epoch 1' \
 --define 'use_source_date_epoch_as_buildtime 1' launch.spec
pkg=adaptation-marble-init-policy-0.1-1.current1.kgsl1.aarch64
cp "/build/rpm/RPMS/aarch64/$pkg.rpm" policy.rpm
rpm -K --nosignature policy.rpm
[ "$(rpm -qp --qf '%{NEVRA}' policy.rpm)" = "$pkg" ]
rpm -qp --qf 'package=%{NEVRA}|%{SHA1HEADER}\n[file=%{FILENAMES}|%{FILEMODES:octal}|%{FILEDIGESTS}\n]' policy.rpm
rpm -qp --requires policy.rpm
[ -z "$(rpm -qp --scripts policy.rpm)" ] && [ -z "$(rpm -qp --triggers policy.rpm)" ] && [ -z "$(rpm -qp --filetriggers policy.rpm)" ] ||exit 12
echo "scriptlets=0|triggers=0|selection=kgsl-validated"
