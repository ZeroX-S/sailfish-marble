#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
out=$(realpath -m "$1")
[ ! -e "$out" ]
tmp=$(mktemp -d);trap 'rm -rf -- "$tmp"' EXIT
for spec in hw iris; do
 rpmbuild -bb --define "_topdir $tmp/build" --define "_sourcedir $here" "$here/$spec.spec"
done
mkdir "$out"
for f in "$tmp"/build/RPMS/noarch/*.rpm; do
 rpm -K --nosignature "$f"
 rpm -qp --dump "$f"
 rpm -qp --scripts "$f"
 install -m644 "$f" "$out/"
done
(cd "$out";sha256sum *.rpm > SHA256SUMS;cat SHA256SUMS)
