#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C SOURCE_DATE_EPOCH=1774483200
out=$PWD/${1:?output directory}
mkdir "$out"
rpmname=adaptation-marble-egl-subdriver-0.1-1.noarch.rpm
tmp=$(mktemp -d "$PWD/egl-stage.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
rpmbuild -bb --define "_topdir $tmp" --define '_buildhost marble-hadk' --define 'clamp_mtime_to_source_date_epoch 1' --define 'use_source_date_epoch_as_buildtime 1' egl-subdriver.spec
p="$tmp/RPMS/noarch/$rpmname"
rpm -K --nosignature "$p"
rpm -qp --scripts "$p"
rpm -qp --qf '%{NEVRA}\n[%{FILENAMES}|%{FILEMODES:octal}|%{FILELINKTOS}\n]' "$p"
[ "$(rpm -qp --qf '%{NEVRA}' "$p")".rpm = "$rpmname" ]
[ "$(rpm -qpl "$p"|wc -l)" -eq 4 ]
[ "$(rpm -qp --qf '%{POSTIN}%{PREUN}%{POSTUN}%{POSTTRANS}' "$p")" = '(none)(none)(none)(none)' ]
cp "$p" "$out/"
(cd "$out";sha256sum "$rpmname")
