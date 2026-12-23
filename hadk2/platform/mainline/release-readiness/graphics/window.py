#!/usr/bin/env python3
"""Bundle only the corrected ICD, the test applications and pinned Mesa loader."""
import hashlib,io,tarfile,sys
from pathlib import Path
def sha(v):return hashlib.sha256(v).hexdigest()
d=Path(sys.argv[1])
if sha((d/'raw.tar').read_bytes())!='1dbc178acf3ff5c6f47ce95ce0e64d75c292e2c20dd56a0439259543139845af':raise ValueError('reference archive')
with tarfile.open(d/'raw.tar') as t:
    data={f.name:t.extractfile(f).read() for f in t if f.name not in ('SHA256SUMS','reference.so')}
data['wayland-test']=(d/'wayland-test').read_bytes()
if sha(data['wayland-test'])!='6fed5f7ba3f64d277767d1c793c7042accd8647583b9b2c3806e5c9f7b72981b':raise ValueError('window test')
data['SHA256SUMS']=''.join(sha(v)+'  '+k+'\n' for k,v in sorted(data.items())).encode()
with tarfile.open(d/'window.tar','w',format=tarfile.USTAR_FORMAT) as t:
    for name,b in sorted(data.items()):
        header=tarfile.TarInfo(name);header.mtime=1797552000;header.mode=0o644;header.size=len(b)
        t.addfile(header,io.BytesIO(b))
print(sha((d/'window.tar').read_bytes())+'  window.tar')
