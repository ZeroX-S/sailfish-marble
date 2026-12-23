"""Collect only packages with the exact immutable metadata identifier installed."""
from pathlib import Path
import sys,hashlib,struct,json,shutil,re
def header(path):
    with path.open('rb') as f:
        leader=f.read(96)
        if leader[:4]!=b'\xed\xab\xee\xdb':raise ValueError('not RPM')
        hdr=f.read(16)
        if hdr[:3]!=b'\x8e\xad\xe8':raise ValueError('signature')
        count,size=struct.unpack('>II',hdr[8:])
        fields=f.read(count*16)
        buf=f.read(size)
        for tag,t,pos,n in struct.iter_unpack('>IIII',fields):
            if tag==269 and t==6:
                return buf[pos:].split(b'\0')[0].decode()
        raise ValueError('missing header identity')
def collect(d):
    paths=[Path(x) for x in (d/'rpms.txt').read_text().splitlines()]
    out=d/'inputs';out.mkdir(exist_ok=True)
    entries={}
    for line in (d/'packages.log').read_text().splitlines():
        if line.startswith('pkg|'):
            _,name,nevra,size,digest=line.split('|')
            matches=[p for p in paths if p.name==nevra+'.rpm' and p.is_file() and header(p)==digest]
            if not matches:
                print('unavailable',nevra);continue
            allhash={hashlib.sha256(p.read_bytes()).hexdigest() for p in matches}
            if len(allhash)!=1:raise ValueError('duplicate variants '+nevra)
            p=sorted(matches,key=lambda a:(len(str(a)),str(a)))[0]
            target=out/p.name
            if not target.exists():shutil.copyfile(p,target)
            require=next(iter(allhash))
            if hashlib.sha256(target.read_bytes()).hexdigest()!=require:raise ValueError(target)
            entries[name]=dict(nevra=nevra,header=digest,sha256=require,source=str(p),size=int(size))
    print('matched',len(entries),'expanded',sum(x['size'] for x in entries.values()))
    (d/'inputs.json').write_text(json.dumps(entries,indent=2,sort_keys=True)+'\n')
if __name__=='__main__':collect(Path(sys.argv[1]))
