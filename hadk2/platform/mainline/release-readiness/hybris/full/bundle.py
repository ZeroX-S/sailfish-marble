#!/usr/bin/env python3
"""Digest-pinned original and candidate binary packages and isolated probes."""
import hashlib,json,tarfile,io,sys,os
from pathlib import Path
from abi import digest,check
here=Path(__file__).resolve().parent
out=Path(sys.argv[1]); probes=Path(sys.argv[2])/'dhd'
os.umask(0o077)
def hashof(b):return hashlib.sha256(b).hexdigest()
for name in ('records.json','full-abi.json','runtime-abi.json'):
    check((out/'pkg01'/name).read_bytes()==(out/'pkg02'/name).read_bytes(),name)
check(digest(out/'pkg01/records.json')=='8c7f31cac6add331abc0ad0275cf64d3ce2e349d29388e416379371f9386c305','package records')
entries={}
def put(p,sub,h):
    check(digest(p)==h,p)
    entries[sub+p.name]=p.read_bytes()
for line in (here/'stock.lock').read_text().splitlines():
    h,url=line.split()
    put(out/'stock'/Path(url).name,'old/',h)
records=json.loads((out/'pkg01/records.json').read_text())
for name,rec in records.items():
    rpm=rec['nevra']+'.rpm'
    check(digest(out/'pkg02/new'/rpm)==rec['sha256'],name)
    put(out/'pkg01/new'/rpm,'new/',rec['sha256'])
for n,h in [('verify','847c68954120e0174f544061acd51ea189104a41efce1273f8878daf403182a2'),
            ('window','8646f707658df8acc48d24f016be1573d5ff58158a58188d769d0579fb26c69e'),
            ('buffer','1bf8b85dbd9f42679c8d1796283b1a6fe66163a5fdda8f977d05929ad0f6905e')]:
    put(probes/n,'',h)
check(len(entries)==15,'incomplete')
entries['old-headers']=''.join(n+' '+rec['old']+'\n' for n,rec in sorted(records.items())).encode()
entries['new-versions']=''.join(r+'\n' for r in sorted(v['nevra'] for v in records.values())).encode()
entries['SHA256SUMS']=''.join(hashof(b)+'  '+n+'\n' for n,b in sorted(entries.items())).encode()
target=out/'hybris-trial.tar'
with tarfile.open(target,'w',format=tarfile.USTAR_FORMAT) as t:
    for n,b in sorted(entries.items()):
        e=tarfile.TarInfo(n);e.size=len(b);e.mode=0o600;e.mtime=1774483200
        t.addfile(e,io.BytesIO(b))
(out/'trial.sha256').write_text(digest(target)+'  '+target.name+'\n')
print(digest(target))
