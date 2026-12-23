#!/usr/bin/env python3
from pathlib import Path
import hashlib,sys,tarfile,io,os
def sha(v):return hashlib.sha256(v).hexdigest()
d=Path(sys.argv[1])
pkg=Path(sys.argv[2])
os.umask(0o077)
checks={'qt-server':'2490e5e5587e596f5c6b11d84529f6099f1c5cb722a7c549ccaa208fe12a9996',
        'qt-window':'e215841d42150e5fca061972eb62207f696f0a170e58c77e239395da5d6cb2c0',
        'frames':'8736d1124727df944156a075a805f8e997efdd067b14a2d123e930a30e20d43b',
        'wayland-test':'6fed5f7ba3f64d277767d1c793c7042accd8647583b9b2c3806e5c9f7b72981b'}
edition='2' if '--alpha' in sys.argv[3:] else '1'
if edition=='2':
    checks.update({'alpha-server':'97d77d6419a5e0659f1f7a994d5108447bd86e22dae02779f8bfc04fc3afea5f',
                   'alpha-window':'97f08b8e8bad558fe6111df269e63e91267fa25f602d160847dfda6ac8b821c0'})
out=d/('runtime2.tar' if edition=='2' else 'runtime.tar')
files={}
for n,h in checks.items():
    b=(d/n).read_bytes()
    if sha(b)!=h:raise ValueError(n)
    files[n]=b
rpm=pkg/f'adaptation-marble-private-turnip-26.1.0-{edition}.aarch64.rpm'
files[rpm.name]=rpm.read_bytes()
if sha(files[rpm.name])+'  '+rpm.name+'\n'!=(pkg/'SHA256SUMS').read_text():raise ValueError('RPM')
files['SHA256SUMS']=''.join(sha(b)+'  '+n+'\n' for n,b in sorted(files.items())).encode()
with tarfile.open(out,'w',format=tarfile.USTAR_FORMAT) as t:
    for n,b in sorted(files.items()):
        item=tarfile.TarInfo(n);item.size=len(b);item.mode=0o644;item.mtime=1797552000
        t.addfile(item,io.BytesIO(b))
print(sha(out.read_bytes())+'  '+out.name)
