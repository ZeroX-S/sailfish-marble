#!/bin/bash
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
payload=$(realpath -e "$1")
old=$(realpath -e "$2")
out=$(realpath -m "$3")
printf '%s  %s\n' e089738f0a8f317d0eb4d9779e6f93f3224cbf91d01a9a4d6e7f33b839081588 "$old" |sha256sum -c -
[ ! -e "$out" ]
tmp=$(mktemp -d);trap 'rm -rf "$tmp"' EXIT
sed -e 's/^Release: 1$/Release: 2/' -e 's/0\.1-1\.noarch/0.1-2.noarch/g' \
    -e 's/Restore the original five Marble Pinyin handler\/layout paths from V9./Reset composition when changing to hidden or nonpredictive input./' \
    -e 's/^Summary:.*/Summary: Clear Marble Pinyin suggestions on editor context changes/' \
    "$src/../build-rpm.sh" > "$tmp/package.sh"
bash "$tmp/package.sh" "$payload" "$tmp/out"
rpm=$(realpath "$tmp"/out/*.rpm)
for arg in -l --scripts --requires --triggers --conflicts; do
  diff -u <(rpm -qp "$arg" "$old") <(rpm -qp "$arg" "$rpm")
done
python3 - "$old" "$rpm" <<'PY'
import subprocess as sp,sys,json,hashlib
from pathlib import Path
def inventory(f):
 fmt='[%{FILENAMES}|%{FILEMODES}|%{FILEUSERNAME}|%{FILEGROUPNAME}|%{FILEDIGESTS}|%{FILELINKTOS}|%{FILEFLAGS}\n]'
 return {x[0]:x[1:] for l in sp.check_output(['rpm','-qp','--qf',fmt,f],text=True).splitlines() if (x:=l.split('|'))}
old,new=map(Path,sys.argv[1:])
a,b=inventory(old),inventory(new)
changed=[k for k in a if a[k]!=b[k]]
assert set(a)==set(b) and len(a)==5
assert changed==['/usr/share/maliit/plugins/com/jolla/handlers/MarblePinyinInputHandler.qml']
k=changed[0]
assert a[k][:3]==b[k][:3] and a[k][4:]==b[k][4:]
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
(new.parent/'review.json').write_text(json.dumps(dict(before=sha(old),after=sha(new),changed=changed,after_digest=b[k][3]),indent=2)+'\n')
PY
mv "$tmp/out" "$out"
