#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C
base=$(realpath -e "$1")
out=$(realpath -m "$2")
here=$(cd -- "$(dirname -- "$0")" && pwd)
[ "$(uname -m)" = aarch64 ]
[ ! -e "$out" ]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
helpers="$work/payload/usr/libexec/marble-kgsl-ready"
python3 "$here/prepare.py" "$base" "$helpers"
install -m755 "$here/wait-gpu-ready.sh" "$helpers/"
install -Dm644 "$here/zz-marble-kgsl-ready.conf" "$work/payload/etc/systemd/system/marble-halium-hwc2-prepare.service.d/zz-marble-kgsl-ready.conf"
for script in "$helpers"/*.sh; do sh -n "$script";done
python3 "$here/test.py" "$base" "$helpers"
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$here/kgsl-ready.spec"
rpm=$work/rpmbuild/RPMS/aarch64/adaptation-marble-kgsl-ready-0.1-1.aarch64.rpm
rpm -K --nosignature "$rpm"
rpm -qp --scripts "$rpm"
rpm -qp --requires "$rpm"
rpm -qp --dump "$rpm"
mkdir -p "$out"
cp -a "$work/payload" "$out/"
install -m644 "$rpm" "$out/"
sha256sum "$rpm"
