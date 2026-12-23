#!/bin/bash
export COPYFILE_DISABLE=1
# Package and validate %prep only. %build requires a complete BSO target.
set -euo pipefail
export LC_ALL=C SOURCE_DATE_EPOCH=1774483200
d=$PWD
opts=(--define "_topdir $d/rpmbuild" --define "_sourcedir $d/source" --define '_buildhost marble-hadk' --define '_source_date_epoch 1774483200')
spec="$d/source/libhybris.spec"
rpmspec -P "${opts[@]}" "$spec" > prepared.spec
rpmbuild -bs "${opts[@]}" "$spec"
srpm=$(find "$d/rpmbuild/SRPMS" -name '*.src.rpm' -print -quit)
rpm -K --nosignature "$srpm"
rpm -qpl "$srpm"
rpmbuild -bp --nodeps "${opts[@]}" "$spec"
grep -Fx 'libhybris_platformcommon_la_LIBADD = $(top_builddir)/gralloc/libgralloc.la' \
 "$d/rpmbuild/BUILD/libhybris-0.0.5.58/libhybris/hybris/platforms/common/Makefile.am"
# Check the spec's ELF gates against the already-built candidate and then
# force a known missing-dependency failure with the control.
testdir=$(mktemp -d)
trap 'rm -rf -- "$testdir"' EXIT
awk '/^%check$/{emit=1;next}/^%post /{emit=0}emit' "$spec" |sed 's@%{buildroot}%{_libdir}@$1@g' > "$testdir/check.sh"
ln -s "$d/release.lib/libgralloc.so.1" "$testdir/libgralloc.so.1"
ln -s "$d/baseline.so" "$testdir/libhybris-platformcommon.so.1"
if bash "$testdir/check.sh" "$testdir";then echo 'missing regression not caught';exit 3;fi
ln -sfn "$d/fixed.so" "$testdir/libhybris-platformcommon.so.1"
bash "$testdir/check.sh" "$testdir"
echo 'srpm_prep=pass|link_regression_detection=pass|full_binary_package=pending'
