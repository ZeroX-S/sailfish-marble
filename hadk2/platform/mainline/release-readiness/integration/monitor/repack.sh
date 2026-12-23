#!/bin/bash
export COPYFILE_DISABLE=1
# Build later MCE revision for the live ABI and a separate hadk2 engineering root.
set -euo pipefail
export LC_ALL=C SOURCE_DATE_EPOCH=1797552000
sha256sum -c SHA256SUMS
[ "$(sha256sum 93-marble-memory.ini|cut -d' ' -f1)" = 87f225f6ca05179e05f0829525a76c7e07b50a734b7ed7c53b46cf91b863e00b ]
[ "$(sha256sum marble-thermal.so|cut -d' ' -f1)" = 53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225 ]
grep -Fx 'Release: 2' memory.spec
./test-memory
sed -e 's/^Release: 2$/Release: 2.hadk2.3/' \
 -e '/^Requires: adaptation-marble-halium-official-std = 0.1-19$/s/$/.hadk2.2/' \
 -e '/^Requires: mce/i Requires: kernel-uname-r(7.2.8-marble-hadk2)' memory.spec >next.spec
root=$PWD
for mode in live next;do
 spec=memory.spec
 rel=2
 if [ "$mode" = next ];then spec=next.spec;rel=2.hadk2.3;fi
 name=adaptation-marble-mce-memory-0.1-$rel.aarch64
 for r in 1 2;do
  tmp=$(mktemp -d "$root/build.XXXXXXXX")
  rpmbuild -bb --define "_topdir $tmp" --define "_sourcedir $root" --define '_buildhost marble-hadk' --define 'clamp_mtime_to_source_date_epoch 1' --define 'use_source_date_epoch_as_buildtime 1' "$spec" > "$mode-$r.log" 2>&1
  p=$tmp/RPMS/aarch64/$name.rpm
  rpm -K --nosignature "$p"
  [ "$(rpm -qp --qf '%{NEVRA}' "$p")" = "$name" ]
  [ "$(rpm -qpl "$p"|wc -l)" = 2 ]
  [ "$(rpm -qp --qf '%{POSTIN}|%{POSTUN}|%{PREUN}|%{POSTTRANS}' "$p")" = '(none)|(none)|(none)|(none)' ]
  [ "$(rpm -qp --qf '[%{FILENAMES}|%{FILEDIGESTS}\n]' "$p" |sort)" = "$(printf '/etc/mce/93-marble-memory.ini|%s\n/usr/lib64/mce/modules/marble-mempsi.so|%s\n' "$(sha256sum 93-marble-memory.ini|cut -d' ' -f1)" "$(sha256sum marble-mempsi.so|cut -d' ' -f1)")" ]
  if [ "$r" = 1 ];then cp "$p" .;rpm -qp --requires "$p";else cmp "$name.rpm" "$p";fi
  rm -rf -- "$tmp"
 done
 sha256sum "$name.rpm"
done
