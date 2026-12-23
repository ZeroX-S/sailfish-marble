#!/usr/bin/env python3
"""Retain the appropriate IPHB version in each small observer build."""
from trial import *
import json
CURRENT='18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691'
NEW='ef8336dc3d0bffe5d5bfbd775ae61f2a4ad3c480493380da7d80c28158faa9ac'
IPHB='711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f'
NAME='adaptation-marble-dsme-temperature'
VERSIONS={'phone':'1.current2','hadk2':'1.hadk2.8'}
OLD='b9981e4c9dbb290ed4ca84b2401a934a8187db4f662c4fc2e23f6cd0f21a298d'
BASE='53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225'
def data(d,source):
    spec=verified(here/'temperature.spec','5e54e6fc1aa23299cebc5c8918b86fabcfa49461ebbeb6c62f639087f4b874e8')
    current=verified(here.parents[2]/'thermal/modules.conf',CURRENT)
    donor=d.parent/'sleep-20261219/timing-rpm/updated.rpm'
    verified(donor,OLD)
    def extract(k):
        return subprocess.check_output(['tar','-xOf',donor,'./'+k],timeout=5)
    iphb=extract('usr/lib64/dsme/marble-iphb.so')
    nxt=extract('etc/dsme/modules.conf')
    need(sha(iphb)==IPHB and sha(nxt)==NEW and nxt==current.replace(b'iphb.so\n',b'marble-iphb.so\n'),'timing fix')
    need(sha(extract('usr/lib64/dsme/marble-thermal.so'))==BASE,'donor thermal')
    return {'temperature.spec':spec,'current.conf':current,'updated.conf':nxt,'marble-iphb.so':iphb,
            'observer.so':verified(d/source/'observer.so',OBSERVER)}
def tools(d):
    old=d.parent/'usb-supply-20261219'
    cfg=json.loads(verified(old/'tool-inputs.json','58c3cb78fac30c989677c469ef7d3c173f141665042777feca19e550adc854bb'))
    parts={}
    for k in ['rpm-build','rpm-build-libs','elfutils-libelf','elfutils-libs','libgomp']:
        r=cfg[k];p=old/'tools'/r['file']
        need(build.digest(p)==r['sha256'] and p.stat().st_size==r['size'] and not p.is_symlink(),k)
        parts['tools/'+p.name]=p
    return parts
def helpers():
    need(build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','runner')
    build.names=['phone.rpm','hadk2.rpm']
    a,b=build.scripts()
    return a,b.replace('size=448m','size=144m').replace(' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.5')
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(len(sys.argv)==5 and d.name=='power-session-20261219' and re.fullmatch('pack[0-9]+',sys.argv[2]) and re.fullmatch('build[0-9]+',sys.argv[3]) and os.getuid()!=0,'workspace')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/sys.argv[2];out.mkdir()
        parts=tools(d)
        for name,b in data(d,sys.argv[3]).items():
            p=out/name;p.write_bytes(b);parts['source/'+name]=p
        a,s=helpers()
        build.submit(build.transport(Path(sys.argv[4])),out,parts,a,s,here/'pack.sh')
