"""Extract the monitor timer sources only, after verifying the existing Linux archive."""
import sys,os,hashlib,re,tarfile,time,json,lzma
from pathlib import Path
def need(ok,what):
    if not ok:raise ValueError(what)
def sha(data):return hashlib.sha256(data).hexdigest()
def source(d):
    base=d.parent/'inputs'
    recipe=base/'pmaports/device/testing/linux-xiaomi-marble'
    entry=recipe/'APKBUILD'
    need(sha(entry.read_bytes())=='27863596b715a4337c876d2ff6047cbe343e4cfe0e686c254bf79f11b78dce47','manifest')
    pins=re.findall(r'^([0-9a-f]{128})  ([-\w.]+)$',entry.read_text(),re.M)
    path=base/'linux-7.2.8.tar.xz'
    need(pins[0][1]==path.name and not path.is_symlink(),'source')
    folder=d/'ath11k';folder.mkdir()
    want={'dp_rx.c','dp_rx.h','dp.c','dp.h','core.c','core.h','debugfs.c','debugfs.h','mac.c','hw.c','hw.h','pci.c','wmi.c','dp_mon.c','dp_mon.h','hal.h'}
    prefix='linux-7.2.8/drivers/net/wireless/ath/ath11k/'
    for key,name in pins[1:]:
        if not name.endswith('.patch'):continue
        raw=(recipe/name).read_bytes()
        need(hashlib.sha512(raw).hexdigest()==key,name)
        for ln in raw.splitlines():
            if ln.startswith(b'+++ b/drivers/net/wireless/ath/ath11k/'):
                need(ln.split(b'/')[-1].decode() not in want,name)
    h=hashlib.sha512()
    with path.open('rb') as f:
        while chunk:=f.read(262144):
            h.update(chunk);time.sleep(len(chunk)/8388608)
    need(h.hexdigest()==pins[0][0],'input')
    hashes={}
    class Paced:
        def read(self,n):
            block=src.read(n)
            if block:time.sleep(len(block)/16777216)
            return block
    with lzma.open(path,'rb') as src,tarfile.open(fileobj=Paced(),mode='r|',bufsize=262144) as tar:
        for member in tar:
            if not member.name.startswith(prefix):
                if hashes:break
                continue
            k=member.name[len(prefix):]
            if k not in want:continue
            need(k not in hashes and member.isfile() and 0<member.size<1200000,'file')
            buf=tar.extractfile(member).read()
            hashes[k]=sha(buf);(folder/k).write_bytes(buf)
    need({'dp_rx.c','dp.c','mac.c','core.c','core.h','dp.h'}<=hashes.keys(),'missing driver inputs')
    return dict(linux=h.hexdigest(),files=hashes)
if __name__=='__main__':
    os.umask(0o077)
    print(json.dumps(source(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
