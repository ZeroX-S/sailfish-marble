#!/bin/sh
export COPYFILE_DISABLE=1
set -eu
cd /build
umask 022
ulimit -t 12
ulimit -v 160000
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 RPM_BUILD_NCPUS=1 ZSTD_NBTHREADS=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /usr/bin/gcc ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo "scope=keyboard-packaging|cpu=0|caps=0|jobs=1|compiler=0|vmem_kib=$(ulimit -v)"
sleep 1
rpmbuild -bb --define '_topdir /build/rpm' --define '_sourcedir /build'  --define '_buildhost marble-native' --define '_binary_payload w6.zstdio'  --define '_smp_build_ncpus 1' --define 'clamp_mtime_to_source_date_epoch 1'  --define 'use_source_date_epoch_as_buildtime 1' keyboard.spec
pkg=adaptation-marble-pinyin-compat-0.1-4.noarch
cp "/build/rpm/RPMS/noarch/$pkg.rpm" keyboard.rpm
rpm -K --nosignature keyboard.rpm
[ "$(rpm -qp --qf '%{NEVRA}' keyboard.rpm)" = "$pkg" ]
rpm -qp --qf 'package=%{NEVRA}|%{SHA1HEADER}
[file=%{FILENAMES}|%{FILEMODES:octal}|%{FILEDIGESTS}
]' keyboard.rpm
[ -z "$(rpm -qp --scripts keyboard.rpm)" ] && [ -z "$(rpm -qp --triggers keyboard.rpm)" ] && [ -z "$(rpm -qp --filetriggers keyboard.rpm)" ]
echo "scriptlets=0|triggers=0|activation=0|stock_overwrite=0"
rpm -qpR keyboard.rpm
rpm -qp --qf '[%{FILENAMES}|%{FILELINKTOS}\n]' keyboard.rpm |grep -E '[|].+'
