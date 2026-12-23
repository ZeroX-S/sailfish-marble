#!/bin/bash
# Only for the interrupted private hadk2 object tree from the Dec 19 capture.
# Preserve the incomplete terminal-stage files and leave the baseline untouched.
set -euo pipefail
umask 077
base=$(pwd -P)
[[ "$base" = /var/tmp/marble-kabi.PJh4cXte && $(id -u) != 0 ]]
old=marble-kernel-rebuild19.service
[ "$(systemctl --user show "$old" -p LoadState --value)" = not-found ]
[ "$(systemctl --user show "$old" -p ActiveState --value)" = inactive ]
dest=$(sed -n 's/^scratch=//p' clean-19.log)
[ "$dest" = /var/tmp/marble-clean.wbpm6qST ] && [ ! -L "$dest" ] || exit 2
cd "$dest"
[ ! -e power-abi/release-tree ] && [ ! -e power-abi/interrupted ] && [ ! -e obj ] || exit 3
[ "$(realpath power-abi/obj)" = "$dest/power-abi/obj" ]
sha256sum --strict -c - <<'HASH'
62fdf05b21c3b2ad0510c4b3c6d39e1387225e6e16cdd0d55bd3008b832713f5  power-abi/fresh.sh
735f0ed013fb8074b53e50a9795a4de44283253c311f55793167b9aa65ef2030  power-abi/obj/arch/arm64/boot/Image
ed26da2838e7cbacb8fc37a3fe5da31bf1a351940308f714fd42148eb437cece  power-abi/obj/.config
727ab055fc12f3668b6991fe065376f4539ed6c4768a9a04505c290b1b46db19  power-abi/obj/Module.symvers
2f3c037996a2935c0b3cfcc43fea9c43270536c8f8aaf3cdc2dfa81db94ccc5a  power-abi/obj/System.map
HASH
(cd linux;sha256sum --quiet -c ../board/overlay.sha256)
(cd power-abi/board/external;sha256sum --quiet -c ../../../board/external.sha256)
python3 - <<'PY'
from pathlib import Path
from collections import Counter
import json
out=Path('power-abi')
p=out/'fresh.sh'
s=p.read_text()
a=s.index('[[ "$base"');b=s.index('trap ',a)
s=s[:a]+s[b:]
s=s[:s.index('test ! -e obj')]+'''cd "$out"
test -d obj && test ! -e release-tree
echo "continuation=module-relink"
'''+s[s.index('b=(make -C'):]
(out/'continue.sh').write_text(s)
work=out/'obj'
targets=[]
for f in work.rglob('*'):
    if not f.is_file() or f.is_symlink():continue
    n=f.name
    if n.endswith(('.ko','.mod.o','.ko.cmd','.mod.o.cmd')):
        targets.append(f)
    elif n.endswith(('.o','.cmd')):
        with f.open('rb') as stream:
            if n.endswith('.o'): assert stream.read(4)==b'\x7fELF',f
            else:
                data=stream.read()
                assert data and b'\0' not in data,f
assert len(targets)>300
q=out/'interrupted'
q.mkdir()
report={}
for f in targets:
    target=q/f.relative_to(work)
    target.parent.mkdir(parents=True,exist_ok=True)
    report[str(f.relative_to(work))]=f.stat().st_size
    f.rename(target)
(out/'quarantine.json').write_text(json.dumps(report,sort_keys=True,indent=2)+'\n')
print('preserved_files',len(report),'empty',sum(n==0 for n in report.values()))
PY
cd /
sudo -n unshare --mount --propagation private -- /bin/bash -eu -c '
 [[ $1 = /var/tmp/marble-clean.wbpm6qST && $2 = /var/tmp/marble-kabi.PJh4cXte ]]
 mount --bind "$1" "$2"
 cd "$2"
 test ! -e obj && test -d power-abi/interrupted && test -f power-abi/continue.sh
 exec setpriv --reuid="$3" --regid="$4" --clear-groups --no-new-privs env -i HOME="$5" PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C /bin/bash power-abi/continue.sh
' bash "$dest" "$base" "$(id -u)" "$(id -g)" "$HOME" > "$dest/power-abi/relink.log" 2>&1
cd "$dest/power-abi"
grep -Fx 'power_build_result=0' relink.log
cmp "$base/power-abi/obj/.config" obj/.config
cmp "$base/power-abi/obj/Module.symvers" obj/Module.symvers
for tree in "$base/power-abi/release-tree" release-tree;do (cd "$tree";sha256sum -c --quiet SHA256SUMS);done
echo 'relink=pass'
