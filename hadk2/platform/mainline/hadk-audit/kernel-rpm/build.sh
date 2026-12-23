#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
archive=$(realpath -e "$1")
listing=$(realpath -e "$2")
out=$(realpath -m "$3")
[ ! -e "$out" ]
printf '8258fd28da0cbe2eff221e434ae6b32971937c952eaba07bbcd2b46cf76adc9d  %s\n' "$archive" |sha256sum -c -
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
cd "$t";mkdir payload
tar --zstd -C payload -xf "$archive" --wildcards 'lib/modules/7.2.8/kernel/*.ko' 'lib/modules/7.2.8/updates/*.ko'
python3 - "$listing" <<'PY'
from pathlib import Path
import hashlib,sys
t=Path(sys.argv[1]).read_text().splitlines()
assert t[-1]=='end_'+t[0]
root=Path('payload/lib/modules/7.2.8')
phone={path[2:]:sha for sha,path in (s.split('  ',1) for s in t[1:t.index('=owners')])}
owned={s.split(' ')[0].split('7.2.8/')[1] for s in t[t.index('=owners')+1:t.index('=active')]}
assert len(phone)==1357 and len(owned)==4 and all(p.startswith('extra/') for p in owned)
local={str(f.relative_to(root)):hashlib.sha256(f.read_bytes()).hexdigest() for f in root.rglob('*.ko')}
assert local=={k:h for k,h in phone.items() if k not in owned}
Path('manifest').write_text(''.join('/lib/modules/7.2.8/'+p+'\n' for p in sorted(local)))
Path('digests').write_text(''.join(local[p]+'  /lib/modules/7.2.8/'+p+'\n' for p in sorted(local)))
PY
rpmbuild -bb --target aarch64 --define "_topdir $t/build" --define "_sourcedir $t" "$here/modules.spec"
pkg=$t/build/RPMS/aarch64/kernel-adaptation-halium-marble-modules-7.2.8-1.aarch64.rpm
rpm -K --nosignature "$pkg"
[ -z "$(rpm -qp --scripts "$pkg")" ]
rpm -qp --qf '[%{FILEDIGESTS}  %{FILENAMES}\n]' "$pkg" |sort -k2|cmp - digests
mkdir "$out"
install -m644 "$pkg" manifest digests "$out/"
sha256sum "$pkg"
echo "rpm_module_records=$(wc -l < manifest)|phone_deploy=0|image_writes=0"
