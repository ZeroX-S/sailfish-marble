#!/usr/bin/env python3
"""Only replace the ALS board RPM in the immutable 48-component fourth trial."""
import hashlib,sys,tarfile,os,io
from pathlib import Path
from headers import check,digest
OLD='board/adaptation-marble-sensorfw-als-0.15.3-1.hadk2.2.aarch64.rpm'
NEW='board/adaptation-marble-sensorfw-als-0.15.3-2.hadk2.5.aarch64.rpm'
PREVIOUS='e7fe3f88273b65af6449fe9f280931eecd5d96117a3eb363b6f4d0e0cee42011'
EXPECTED='e3d93725354bc6dc9e61ab5d7474912282182cf935333115cf899cc61f729284'
def change(rows):
    check(rows.pop(OLD)==PREVIOUS and NEW not in rows,'initial board package')
    rows[NEW]=EXPECTED
def manifest(rows):
    return ''.join(h+'  '+k+'\n' for k,h in sorted(rows.items())).encode()
def build(d):
    out=d/'integration'
    ref=d.parent/'usb-supply-20261219/integration'
    source=ref/'mobile.tar'
    pkg=d/'build8/hadk2.rpm'
    check(digest(source)=='d85db08e93b93d3b24987417cee662956034ed4e5c967250525be11b540984f5','revision 4')
    check(digest(pkg)==EXPECTED,'matched ALS artifact')
    board={ln[66:]:ln[:64] for ln in (ref/'board.sha256').read_text().splitlines()}
    change(board)
    with tarfile.open(source,'r:') as archive:
        members={i.name:i for i in archive}
        rows={ln[66:]:ln[:64] for ln in archive.extractfile('SHA256SUMS').read().decode().splitlines()}
        check(len(members)==113 and len(rows)==112 and set(rows)==set(members)-{'SHA256SUMS'},'input archive')
        versions=archive.extractfile('board-versions').read().decode().splitlines()
        versions.remove(OLD[6:-4]);versions.append(NEW[6:-4])
        payload={NEW:pkg.read_bytes(),'board-versions':('\n'.join(sorted(versions))+'\n').encode()}
        change(rows)
        rows['board-versions']=hashlib.sha256(payload['board-versions']).hexdigest()
        check({k:v for k,v in rows.items() if k.startswith(('board/','base/'))}==board,'full board inventory')
        check(sum(k.endswith('.rpm') for k in rows)==95,'trial RPMs')
        payload['SHA256SUMS']=manifest(rows)
        out.mkdir(mode=0o700)
        with tarfile.open(out/'mobile.tar','x:',format=tarfile.USTAR_FORMAT) as dest:
            for key in sorted([*rows,'SHA256SUMS']):
                desc=tarfile.TarInfo(key);desc.mode=0o600;desc.mtime=1796083200
                if key in payload:
                    desc.size=len(payload[key]);dest.addfile(desc,io.BytesIO(payload[key]))
                else:
                    check(members[key].isfile(),key)
                    desc.size=members[key].size
                    dest.addfile(desc,archive.extractfile(key))
    (out/'board.sha256').write_bytes(manifest(board))
    (out/'mobile.sha256').write_bytes(manifest(rows))
    h=digest(out/'mobile.tar')
    (out/'archive.sha256').write_text(h+'  mobile.tar\n')
    print(h)
if __name__=='__main__':
    os.umask(0o077)
    build(Path(sys.argv[1]).resolve())

