#!/bin/bash
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export LC_ALL=C SOURCE_DATE_EPOCH=1797552000
[[ "$PWD" = /var/tmp/marble-kabi.*/rescue-virt ]]
echo 'e098034a843699200c8c977a991fff73159735bf795d5f72ef672c41a6b1ae81  dropbear-2026.94.tar.bz2'|sha256sum -c -
[ ! -d dropbear-2026.94 ]
tar -xjf dropbear-2026.94.tar.bz2
cd dropbear-2026.94
./configure --disable-zlib --disable-wtmp --disable-lastlog --disable-utmp --disable-utmpx --disable-wtmpx --disable-syslog --enable-static --disable-pam
make -j1 PROGRAMS=dbclient dbclient
file dbclient|grep -F 'statically linked'
strip --strip-unneeded -o ../client dbclient
sha256sum ../client
