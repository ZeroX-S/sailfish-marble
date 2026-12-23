#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
[ "$(uname -m)" = aarch64 ]
[ ! -e output ]
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
rpmbuild -bb --define "_topdir $d/build" --define "_sourcedir $PWD" als.spec
mkdir output
cd output
install -m644 "$d/build/RPMS/aarch64/"*.rpm .
rpm -K --nosignature *.rpm
rpm -qp --requires *.rpm
rpm -qp --dump *.rpm
rpm -qp --scripts *.rpm
sha256sum *.rpm > SHA256SUMS
cat SHA256SUMS
