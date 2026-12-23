#!/usr/bin/env python3
"""Build a separate, inactive library package from the checked ARM64 result."""
from run import *
import runpy,fcntl,json
cache=runpy.run_path(str(here/'build-cache.py'))
builder=cache['build']
RPM='adaptation-marble-gallery-preview-1.0.12-1.aarch64.rpm'
def inventory(d,built):
    label=d.parent/'usb-supply-20261219/tool-inputs.json'
    pin='58c3cb78fac30c989677c469ef7d3c173f141665042777feca19e550adc854bb'
    refs=json.loads(cache['check'](label,pin))
    items={}
    for n in ('rpm-build','rpm-build-libs','elfutils-libelf','elfutils-libs','libgomp'):
        r=refs[n];f=label.parent/'tools'/r['file']
        need(builder.digest(f)==r['sha256'] and f.stat().st_size==r['size'] and not f.is_symlink(),n)
        items['tools/'+f.name]=f
    for p,h in [(d/built/LIB,CANDIDATE),(d/'upstream'/cache['TAR']/'LICENSE.BSD','d0237bece5e118b67cddf270b0c86226a4a2d544ca48343dd025c74cc42858da'),
                (here/'gallery-preview.spec','a8a018ebb46b6a6416b65ff4e7af8bcd6ad2c84e2ad6a7f1fdffbf3f540decbd')]:
        cache['check'](p,h)
        items['source/'+p.name]=p
    return items
def scripts():
    cache['scripts']()
    builder.names=[RPM]
    a,b=builder.scripts()
    return a,b.replace('size=448m','size=160m').replace(' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.4')
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(len(sys.argv)==5 and d.name=='gallery-20261219' and os.getuid()!=0 and re.fullmatch('pack[0-9]+',sys.argv[2]) and re.fullmatch('build[0-9]+',sys.argv[3]),'DIR packN buildN binding')
    with Path(builder.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/sys.argv[2];items=inventory(d,sys.argv[3]);a,b=scripts()
        out.mkdir()
        builder.submit(builder.transport(Path(sys.argv[4])),out,items,a,b,here/'pack.sh')
