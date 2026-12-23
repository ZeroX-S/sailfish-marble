#!/bin/bash
# A fresh directory, one per ABI. Limit extraction to the 40 pinned RPMs.
set -euo pipefail
export LC_ALL=C
[ "$(uname -m)" = aarch64 ]
[ ! -e stock ] && [ ! -e staged ] && [ ! -e owners.json ] || exit 2
awk '$2!~/^(owners|payload)[.]json$/' pin.sha256 |sha256sum -c --quiet -
python3 - <<'PY'
import json,hashlib,pathlib
files=json.load(open('inputs.json'))
assert len(files)==40 and len(list(pathlib.Path('inputs').iterdir()))==40
for key,r in files.items():
    p=pathlib.Path('inputs')/(r['nevra']+'.rpm')
    assert p.is_file() and not p.is_symlink() and r['sha256']==hashlib.sha256(p.read_bytes()).hexdigest()
PY
mkdir stock
for f in inputs/*.rpm;do
 rpm -K --nosignature "$f" >/dev/null
 rpm2cpio "$f"| (cd stock;cpio -idm --quiet --no-absolute-filenames)
done
python3 -B prepare.py
