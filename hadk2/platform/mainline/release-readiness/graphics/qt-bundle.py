import sys,tarfile,io,hashlib
from pathlib import Path
d=Path(sys.argv[1])
def sha(b):return hashlib.sha256(b).hexdigest()
if sha((d/'window.tar').read_bytes())!='6bc9ce4479aca00fa1deb82fb1aaa33a5ace42a0f1d7fbf67cd7fc5015da03c2':raise ValueError('pinned input')
with tarfile.open(d/'window.tar') as t:files={m.name:t.extractfile(m).read() for m in t if m.name!='SHA256SUMS'}
for target in ['qt-server','qt-window']:
    f=(d/target).read_bytes()
    if (sha(f)+'  '+target) not in (d/'qt-build.log').read_text().splitlines(): raise ValueError(target)
    files[target]=f
files['SHA256SUMS']=''.join(sha(v)+'  '+k+'\n' for k,v in sorted(files.items())).encode()
with tarfile.open(d/'qt.tar','w',format=tarfile.USTAR_FORMAT) as t:
    for name,b in sorted(files.items()):
        item=tarfile.TarInfo(name);item.mtime=1797552000;item.mode=0o644;item.size=len(b)
        t.addfile(item,io.BytesIO(b))
print(sha((d/'qt.tar').read_bytes())+'  qt.tar')
