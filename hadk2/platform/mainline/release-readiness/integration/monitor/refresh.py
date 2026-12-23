#!/usr/bin/env python3
"""Derive the exact v2 rollback and staging pair. Leave the v1 trial intact."""
import hashlib, sys, tarfile, io, os
from pathlib import Path
os.umask(0o077)
d=Path(sys.argv[1]).resolve();old=d/'board/private-trial.tar';data={}
def sha(b):return hashlib.sha256(b).hexdigest()
def check(v,m):
    if not v:raise ValueError(m)
check(sha(old.read_bytes())=='183f1d739d46a4079b447377eb3cf6f55da0c144709c7081224ac866967aef3b',old)
with tarfile.open(old) as t:
    for f in t:
        if f.name!='SHA256SUMS':data[f.name]=t.extractfile(f).read()
base='adaptation-marble-mce-memory-0.1-'
pairs=[('old','1','2','28dd5acdd5bf725f121e5c3222532db36a07ddc38b3857a0d8bbfad3626dcee6'),
       ('board','1.hadk2.2','2.hadk2.3','7812769cfba63c7f47dfae64889eeef2e4cfa99c5c165e15ea335f204de4b56f')]
for sub,before,after,h in pairs:
    data.pop(sub+'/'+base+before+'.aarch64.rpm')
    name=base+after+'.aarch64.rpm';b=(d/'monitor'/name).read_bytes()
    check(sha(b)==h,name);data[sub+'/'+name]=b
def sub(k,x,y):
    check(data[k].count(x)==1,k)
    data[k]=data[k].replace(x,y)
sub('old-headers',b'aaddd1fd08b5eb99d5b37586b300e3700fac1a1c',b'75bd3d61fc71463f2265d230941daa219ff7fa98')
sub('board-versions',(base+'1.hadk2.2.aarch64').encode(),(base+'2.hadk2.3.aarch64').encode())
data['SHA256SUMS']=''.join(sha(b)+'  '+n+'\n' for n,b in sorted(data.items())).encode()
out=d/'monitor/private-trial.tar'
with tarfile.open(out,'w',format=tarfile.USTAR_FORMAT) as t:
    for n,b in sorted(data.items()):
        item=tarfile.TarInfo(n);item.size=len(b);item.mode=0o600;item.mtime=1796083200
        t.addfile(item,io.BytesIO(b))
(d/'monitor/trial.sha256').write_text(sha(out.read_bytes())+'  '+out.name+'\n')
(d/'monitor/trial-manifest.sha256').write_bytes(data['SHA256SUMS'])
print(sha(out.read_bytes()))
