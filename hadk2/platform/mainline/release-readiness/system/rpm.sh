#!/bin/bash
export COPYFILE_DISABLE=1
# Assemble immutable, SDK-tested binaries. Resolve all runtime dependencies by RPM.
set -euo pipefail
[ "$(uname -m)" = aarch64 ]
out=$PWD/output
[ ! -e "$out" ]
sha256sum -c SHA256SUMS
python3 src/thermal/builtin-list.py "$PWD/startup.so" > builtin.list
sed '/^marble-thermal\.so$/d' src/thermal/modules.conf |cmp - builtin.list
[ "$(tail -2 src/thermal/modules.conf|head -1)" = marble-thermal.so ]
[ "$(wc -l < src/thermal/modules.conf)" -eq 22 ]
d=$(mktemp -d);trap 'rm -rf -- "$d"' EXIT
cp marble-*.so src/mce/93-marble-memory.ini src/thermal/modules.conf "$d/"
for spec in src/mce/memory.spec src/thermal/thermal.spec;do
 rpmbuild -bb --define "_topdir $d/build" --define "_sourcedir $d" "$spec"
done
mkdir "$out"
for f in "$d"/build/RPMS/aarch64/*.rpm;do
 rpm -K --nosignature "$f"
 rpm -qp --requires "$f"
 rpm -qp --dump "$f"
 install -m644 "$f" "$out/"
done
cd "$out"
sha256sum *.rpm > SHA256SUMS
cat SHA256SUMS
