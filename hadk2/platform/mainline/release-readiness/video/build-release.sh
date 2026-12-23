#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
[ "$(uname -m)" = aarch64 ]
[ ! -e r2 ]
[ "$(grep -v '^#' jolla-gallery.profile)" = 'env GST_PLUGIN_PATH_1_0=/usr/lib64/marble-iris/gstreamer-1.0' ]
echo "739ac03dd1e1c6b7cb113ac5c3891042301490bcdb21148442525980ae3e0ba0  libgstvideo4linux2.so"|sha256sum -c -
d=$(mktemp -d);trap 'rm -rf -- "$d"' EXIT
for spec in gallery iris;do
 rpmbuild -bb --define "_topdir $d/build" --define "_sourcedir $PWD" "$spec.spec"
done
mkdir r2
cd r2
install -m644 "$d/build/RPMS/"*/*.rpm .
rpm -K --nosignature *.rpm
rpm -qp --dump *.rpm
rpm -qp --scripts *.rpm
sha256sum *.rpm | tee SHA256SUMS
