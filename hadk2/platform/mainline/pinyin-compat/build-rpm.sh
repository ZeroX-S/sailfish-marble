#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
payload=$(realpath -e -- "${1:?five-path payload}")
out=$(realpath -m -- "${2:?output directory}")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 - "$payload" <<'PY'
import os,sys
from pathlib import Path
p=Path(sys.argv[1]);base='usr/share/maliit/plugins/com/jolla/'
expected={base+'handlers/MarblePinyinInputHandler.qml',base+'handlers/MarblePinyinPredictor.qml',base+'handlers/Xt9CpInputHandler.qml',base+'layouts/marble_zh_cn_pinyin.conf',base+'layouts/marble_zh_cn_pinyin.qml'}
actual={str(f.relative_to(p)) for f in p.rglob('*') if f.is_file() or f.is_symlink()}
assert actual==expected,(actual,expected)
assert os.readlink(p/(base+'handlers/Xt9CpInputHandler.qml'))=='MarblePinyinInputHandler.qml'
assert os.readlink(p/(base+'layouts/marble_zh_cn_pinyin.qml'))=='zh_cn_pinyin.qml'
print('pinyin_payload_boundary=pass|paths=5|configuration_or_services=0')
PY
cat > "$work/pinyin.spec" <<'SPEC'
Name: adaptation-marble-pinyin-compat
Version: 0.1
Release: 1
Summary: Restore the Marble TT9 Pinyin handler and layout aliases
License: MIT
BuildArch: noarch
Requires: jolla-keyboard = 0.11.13-1.33.1.jolla
Requires: jolla-keyboard-keypad = 0.11.13-1.33.1.jolla
Requires: jolla-keyboard-layout-chinese = 0.11.13-1.33.1.jolla
Requires: tt9-dictionary-zh-cn = 1.4-1.5.1.jolla
%global __os_install_post %{nil}
%global debug_package %{nil}
%description
Restore the original five Marble Pinyin handler/layout paths from V9.
Use the installed TT9 dictionary. Do not change the user's enabled layouts,
restart the keyboard, replace stock owned files, or change MCE settings.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%files
/usr/share/maliit/plugins/com/jolla/handlers/MarblePinyinInputHandler.qml
/usr/share/maliit/plugins/com/jolla/handlers/MarblePinyinPredictor.qml
/usr/share/maliit/plugins/com/jolla/handlers/Xt9CpInputHandler.qml
/usr/share/maliit/plugins/com/jolla/layouts/marble_zh_cn_pinyin.conf
/usr/share/maliit/plugins/com/jolla/layouts/marble_zh_cn_pinyin.qml
SPEC
cp -a "$payload" "$work/payload"
rpmbuild -bb --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/pinyin.spec"
rpm="$work/rpmbuild/RPMS/noarch/adaptation-marble-pinyin-compat-0.1-1.noarch.rpm"
rpm -K --nosignature "$rpm"
mkdir -p "$out";install -m644 "$rpm" "$out/"
sha256sum "$out/$(basename "$rpm")"
