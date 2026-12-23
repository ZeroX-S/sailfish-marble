#!/usr/bin/env python3
import hashlib,tarfile,io,sys,re,os
from pathlib import Path
here=Path(__file__).resolve().parent
def sha(b):return hashlib.sha256(b).hexdigest()
def build(d):
    src=(d.parent/'integration-20261219/monitor/check.tar').read_bytes()
    if sha(src)!='9cfba2bc73e3c91c4417defc2eb23b9d40bf16aee28a5db4b248af047032147e':raise ValueError('old fixture')
    with tarfile.open(fileobj=io.BytesIO(src)) as t:
        drop=t.extractfile('drop').read()
    if sha(drop)!='782d382dcd75dbda40c452b3cccc245969ec22f7f965a2e64351be316f049191':raise ValueError('drop')
    entries={'drop':drop,'enter.sh':(here/'enter.sh').read_bytes(),'query':(here/'query').read_bytes()}
    entries['SHA256SUMS']=''.join(sha(b)+'  '+p+'\n' for p,b in entries.items()).encode()
    out=io.BytesIO()
    with tarfile.open(fileobj=out,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for p,b in entries.items():
            h=tarfile.TarInfo(p);h.mode=0o700;h.size=len(b);t.addfile(h,io.BytesIO(b))
    archive=out.getvalue()
    return archive,(here/'phone.sh').read_text().replace('CHECK_ARCHIVE',sha(archive))
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]);tag=sys.argv[2]
    if not re.fullmatch('probe[0-9]+',tag):raise ValueError(tag)
    blob,script=build(d)
    for ext,b in [('.tar',blob),('.sh',script.encode())]:
        with (d/(tag+ext)).open('xb') as s:s.write(b)
