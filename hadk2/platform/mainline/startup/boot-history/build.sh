#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C
src=$(cd "$(dirname "$0")" && pwd)
out=$(realpath -m "$1")
[ ! -e "$out" ]
tmp=$(mktemp -d);trap 'rm -rf -- "$tmp"' EXIT
sh -n "$src"/collect.sh
python3 "$src/test.py"
mkdir -p "$tmp/check"
cp "$src"/marble-boot-history.* "$tmp/check/"
sed -i "s|^ExecStart=.*|ExecStart=$src/collect.sh|" "$tmp/check/marble-boot-history.service"
systemd-analyze verify "$tmp"/check/marble-boot-history.{path,timer,service}
rpmbuild -bb --define "_topdir $tmp/rpmbuild" --define "_sourcedir $src" "$src/boot-history.spec"
pkg=$tmp/rpmbuild/RPMS/noarch/adaptation-marble-boot-history-0.1-1.noarch.rpm
rpm -K --nosignature "$pkg"
rpm -qp --dump "$pkg"
rpm -qp --requires "$pkg"
mkdir "$out"
install -m644 "$pkg" "$out"
sha256sum "$pkg"
