#!/usr/bin/env python3
"""Build a deterministic test archive. Use exactly one front-end for both drivers."""
from pathlib import Path
import io,hashlib,sys,tarfile
def sha(blob):return hashlib.sha256(blob).hexdigest()
d=Path(sys.argv[1]);archive=d/'gpu.tar'
if sha(archive.read_bytes())!='64653e3f9442eda50e2d009b6a88e18ab22def90a03f99c33ef31b89ac7e08ca':raise ValueError('baseline')
with tarfile.open(archive,'r:') as t:
    content={i.name:t.extractfile(i).read() for i in t if i.name not in ('SHA256SUMS','mesa/libvulkan_freedreno.so')}
for line in (d/'variants.sha256').read_text().splitlines():
    h,name=line.split()
    if name not in ('reference.so','br.so'):raise ValueError(name)
    blob=(d/name).read_bytes()
    if h!=sha(blob):raise ValueError(name)
    content[name]=blob
if len(content)!=8 or content['br.so']==content['reference.so']:raise ValueError('no contrast')
filename='paired.tar'
if len(sys.argv)>2 and sys.argv[2]=='raw':
    filename='raw.tar'
    blob=(d/'raw.so').read_bytes()
    if sha(blob)!='316c6293b32030637cd705b8ac7e9ad8b64841b3fa946392b35f7291232423f6':raise ValueError('ICD mismatch')
    del content['br.so']
    content['raw.so']=blob
content['SHA256SUMS']=''.join(f'{sha(v)}  {k}\n' for k,v in sorted(content.items())).encode()
out=d/filename
with tarfile.open(out,'w',format=tarfile.USTAR_FORMAT) as t:
    for k,b in sorted(content.items()):
        i=tarfile.TarInfo(k);i.size=len(b);i.mode=0o644;i.mtime=1797552000
        t.addfile(i,io.BytesIO(b))
print(sha(out.read_bytes())+'  '+out.name)
