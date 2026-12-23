#!/usr/bin/env python3
"""Rebuild the private six-RPM test archive with the optional Marble EGL link."""
from pathlib import Path
from abi import digest,check
import os, sys, io, hashlib, tarfile
os.umask(0o077)
d=Path(sys.argv[1]);old=d/'hybris-trial.tar';new=d/'hybris-with-egl.tar'
check(digest(old)=='1a6da14fc3fe3757d2b01a533d312c2a4e4bcdd55b299cc251ed0aa4276150af',old)
link=d/'egl1/adaptation-marble-egl-subdriver-0.1-1.noarch.rpm'
check(digest(link)==digest(d/'egl2'/link.name)=='c9f9eadbbd1cde7f9eefa9406f4a6d087a6653240fb0a170cd68223eebb9f4c7',link)
with tarfile.open(old,'r:') as orig:
    entries={f.name:orig.extractfile(f).read() for f in orig if f.isfile() and f.name!='SHA256SUMS'}
entries['path/'+link.name]=link.read_bytes()
entries['SHA256SUMS']=''.join(hashlib.sha256(v).hexdigest()+'  '+k+'\n' for k,v in sorted(entries.items())).encode()
with tarfile.open(new,'w',format=tarfile.USTAR_FORMAT) as t:
    for n,b in sorted(entries.items()):
        e=tarfile.TarInfo(n);e.size=len(b);e.mode=0o600;e.mtime=1774483200
        t.addfile(e,io.BytesIO(b))
(d/'combined.sha256').write_text(digest(new)+'  '+new.name+'\n')
print(digest(new))
