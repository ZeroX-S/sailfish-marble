#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export SOURCE_DATE_EPOCH=1797552000 LC_ALL=C TZ=UTC
[ "$(uname -m)" = aarch64 ]
case "$1" in build-*) ;; *) exit 2;;esac
out=$PWD/$1/rpm-final
mkdir "$out"
cp "$1/candidate/usb_moded" 95-marble-profiles.conf upstream/LICENSE upstream/dbus-gmain/COPYING "$out/"
(cd "$out";echo 'd8ea19c0b3d5c53592ccd1b16b1f8c8a6436700bbf614461428eb2c4e2cf5d1b  usb_moded'|sha256sum -c -)
touch -d "@$SOURCE_DATE_EPOCH" "$out"/*
rpmbuild -bb --define "_topdir $out/build" --define "_sourcedir $out" --define '_buildhost marble-hadk' --define '_binary_payload w6.zstdio' --define 'clamp_mtime_to_source_date_epoch 1' --define 'use_source_date_epoch_as_buildtime 1' marble-usb.spec
cp "$out"/build/RPMS/aarch64/*.rpm "$out/"
cd "$out"
rpm -K --nosignature *.rpm
rpm -qp --requires *.rpm > requires
rpm -qpl *.rpm > files
[ -z "$(rpm -qp --scripts *.rpm)" ] && [ -z "$(rpm -qp --triggers *.rpm)" ] || exit 3
grep -Fq 'libsailfishaccesscontrol.so.0' requires
grep -Fq 'libdsme.so.0' requires
sha256sum *.rpm > SHA256SUMS
cat SHA256SUMS
