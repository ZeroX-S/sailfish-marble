#!/usr/bin/env python3
"""Stream an immutable upgrade fixture, changing DSME and USB only.
No raw block devices or system package roots are used.
"""
from pathlib import Path
import hashlib,json,tarfile,io,sys,os
here=Path(__file__).resolve().parent
def require(ok,why):
    if not ok: raise ValueError(str(why))
def sha(p):
    with p.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
def digest(b):return hashlib.sha256(b).hexdigest()
def build(d,target):
    w=d.parent
    archive=w/'integration-20261219/monitor/private-trial.tar'
    require(sha(archive)=='e73fea4965c7642ebd4d821c9fb713e9c58c7123909bd90c517050b01f624bb3',archive)
    previous=w/'combined-20261219/final.sha256'
    require(sha(previous)=='b9115a6c699dc0f033ba5d4ec7e8295159b8b5c186382bdcb7113ec25f047857','release 3')
    board={line[66:]:line[:64] for line in previous.read_text().splitlines()}
    require(board.pop('board/adaptation-marble-usb-modes-0.86.0+mer71-1.aarch64.rpm')=='a066b04efc3f77818d49fa13e9aa26aa1b228b419e16594ae4ef0603a17521ca','original usb')
    prefix='board/adaptation-marble-dsme-temperature-0.1-1.hadk2.'
    usb='board/adaptation-marble-usb-modes-0.86.0+mer71-2.aarch64.rpm'
    board[usb]='3e81c2ff38bfcf62560913afd438b94688e278511ba44db30087b8ebcf439da5'
    files={usb:d/'trial3/usb_modes.rpm',prefix+'4.aarch64.rpm':w/'sleep-20261219/timing-rpm/updated.rpm'}
    for k,p in files.items():require(sha(p)==board[k],k)
    with tarfile.open(archive,'r:') as orig:
        entries={r.name:r for r in orig}
        require(len(entries)==len(orig.getmembers())==112 and all(x.isreg() for x in entries.values()),'archive table')
        checks={s[66:]:s[:64] for s in orig.extractfile('SHA256SUMS').read().decode().splitlines()}
        require(set(checks)==entries.keys()-{'SHA256SUMS'},'archive list')
        require(checks.pop(prefix+'2.aarch64.rpm')=='697abc43888bc0f4a28ee8e8ba288ede6fec96b4585d16b0b4aed758895f2fcb','prev DSME')
        versions=orig.extractfile('board-versions').read().decode().splitlines()
        require(len(versions)==40,'old board')
        versions.remove(prefix[6:]+'2.aarch64')
        versions.extend([k[6:-4] for k in files])
        raw=('\n'.join(sorted(versions))+'\n').encode()
        checks['board-versions']=digest(raw)
        for name in files:checks[name]=board[name]
        require({k:v for k,v in checks.items() if k.startswith(('base/','board/'))}==board,'bundle mismatch')
        require(sum(k.endswith('.rpm') for k in checks)==95,'RPM inputs')
        manifest=''.join(h+'  '+k+'\n' for k,h in sorted(checks.items())).encode()
        with tarfile.open(target/'mobile.tar','x:',format=tarfile.USTAR_FORMAT) as out:
            for name in sorted([*checks,'SHA256SUMS']):
                member=tarfile.TarInfo(name)
                member.mode=0o600;member.mtime=1796083200
                if name in ['SHA256SUMS','board-versions']:
                    b=raw if name=='board-versions' else manifest
                    member.size=len(b);out.addfile(member,io.BytesIO(b))
                elif name in files:
                    member.size=files[name].stat().st_size
                    with files[name].open('rb') as stream:out.addfile(member,stream)
                else:
                    old=entries[name];member.size=old.size
                    out.addfile(member,orig.extractfile(old))
    (target/'mobile.sha256').write_bytes(manifest)
    (target/'board.sha256').write_text(''.join(h+'  '+k+'\n' for k,h in sorted(board.items())))
    (target/'archive.sha256').write_text(sha(target/'mobile.tar')+'  mobile.tar\n')
    print((target/'archive.sha256').read_text().strip())
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    dest=d/'integration';dest.mkdir()
    build(d,dest)
