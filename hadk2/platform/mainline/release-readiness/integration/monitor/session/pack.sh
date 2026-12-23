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
sha256sum observer.so current.conf updated.conf marble-iphb.so
for tag in phone hadk2;do
 case "$tag" in
  phone) ver=1.current2;board=0.1-19;abi=0;;
  hadk2) ver=1.hadk2.8;board=0.1-19.hadk2.2;abi=1;;
 esac
 sleep 1
 rpmbuild -bb --define "_topdir /build/pack-$tag" --define '_sourcedir /build' \
 --define "_buildhost marble-native" --define '_binary_payload w6.zstdio' \
 --define "board_release $board" --define "newabi $abi" --define "marble_rev $ver" \
 --define '_smp_build_ncpus 1' --define 'clamp_mtime_to_source_date_epoch 1' \
 --define 'use_source_date_epoch_as_buildtime 1' temperature.spec
 pkg=adaptation-marble-dsme-temperature-0.1-$ver.aarch64
 cp "/build/pack-$tag/RPMS/aarch64/$pkg.rpm" "$tag.rpm"
 rpm -K --nosignature "$tag.rpm"
 [ "$(rpm -qp --qf '%{NEVRA}' "$tag.rpm")" = "$pkg" ]
 rpm -qp --qf 'package=%{NEVRA}|%{SHA1HEADER}\n[%{FILENAMES}|%{FILEMODES:octal}|%{FILEDIGESTS}\n]' "$tag.rpm"
 rpm -qp --requires "$tag.rpm"
 [ -z "$(rpm -qp --triggers "$tag.rpm")" ] && [ -z "$(rpm -qp --filetriggers "$tag.rpm")" ] ||exit 52
 if rpm -qp --provides "$tag.rpm"|grep -v '^adaptation-marble-dsme-temperature';then exit 53;fi
 [ "$(rpm -qp --qf '%{POSTIN}|%{PREUN}|%{POSTUN}|%{POSTTRANS}' "$tag.rpm")" = '(none)|(none)|(none)|(none)' ]
 rpm -qp --qf '%{PREIN}\n' "$tag.rpm" > "$tag.pre"
 sh -n "$tag.pre"
 cat "$tag.pre"
 sha256sum "$tag.pre"
done
cmp phone.pre hadk2.pre
echo 'private_packages=verified|pre=1|triggers=0|activation=0'
