#!/usr/bin/env python3
"""Prepare one deterministic, temporary package test. No contact with phone."""
from pathlib import Path
import sys,tarfile,io,hashlib
from paired import here,generate,patch
def bundle(d):
    bio=io.BytesIO()
    pins=['a066b04efc3f77818d49fa13e9aa26aa1b228b419e16594ae4ef0603a17521ca','3e81c2ff38bfcf62560913afd438b94688e278511ba44db30087b8ebcf439da5']
    with tarfile.open(fileobj=bio,mode='w',format=tarfile.USTAR_FORMAT) as out:
        v1=d.parent/'mtp-20261219/adaptation-marble-usb-modes-0.86.0+mer71-1.aarch64.rpm'
        for index,file in enumerate([v1,d/'trial3/usb_modes.rpm']):
            blob=file.read_bytes()
            if hashlib.sha256(blob).hexdigest()!=pins[index]:raise ValueError(file)
            hdr=tarfile.TarInfo(f'v{index+1}.rpm');hdr.mode=0o600;hdr.size=len(blob)
            out.addfile(hdr,io.BytesIO(blob))
    return bio.getvalue()
def script(archive):
    before=(here/'install.inc').read_text().replace('BUNDLE_DIGEST',hashlib.sha256(archive).hexdigest())
    after=(here/'remove.inc').read_text()
    text=patch(generate(),'cp "$PROBE" incoming',before.rstrip())
    return patch(text,'state >after',after+'state >after')
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    archive=bundle(d)
    path=d/'paired-rpms.tar'
    if path.exists():
        if path.read_bytes()!=archive:raise ValueError(path)
    else:
        with path.open('xb') as fd:fd.write(archive)
    sys.stdout.write(script(archive))
