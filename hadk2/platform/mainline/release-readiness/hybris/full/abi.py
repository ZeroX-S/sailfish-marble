#!/usr/bin/env python3
"""Compare runtime ELF contracts against the actual 6 Sailfish BSO payloads."""
import hashlib,json,re,subprocess,sys
from pathlib import Path
def check(v,msg):
    if not v:raise ValueError(msg)
def cmd(*args):return subprocess.check_output(args,text=True)
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def scan(p):
    hdr=cmd('readelf','-h',p);check('AArch64' in hdr and 'ELF64' in hdr,p)
    d=cmd('readelf','-d',p)
    check('RUNPATH' not in d and 'RPATH' not in d and 'TEXTREL' not in d,p)
    exports={}
    for l in cmd('nm','-DP','--defined-only',p).splitlines():
        fields=l.split()
        exports[fields[0]]=[fields[1],fields[3] if len(fields)>3 and fields[1] not in 'TWi' else None]
    libs=re.findall(r'\(NEEDED\).*?\[(.*?)\]',d)
    soname=re.findall(r'\(SONAME\).*?\[(.*?)\]',d)
    imports=[l.split()[0] for l in cmd('nm','-DP','--undefined-only',p).splitlines()]
    return dict(sha256=digest(p),soname=soname,exports=exports,libs=libs,imports=imports)
def collect(original,candidate):
    rows={};table=[]
    for p in sorted((original/'usr/lib64').rglob('*.so*')):
        if p.is_symlink() or not p.is_file():continue
        path=p.relative_to(original)
        a,b=scan(p),scan(candidate/path)
        check(a['soname']==b['soname'],path)
        row={'old':a['sha256'],'new':b['sha256'],'exports':len(a['exports']),'soname':a['soname']}
        for k in ('libs','exports','imports'):
            row[k+'_loss']=sorted(set(a[k])-set(b[k]))
            row[k+'_gain']=sorted(set(b[k])-set(a[k]))
        row['changed']=[name for name in a['exports'].keys()&b['exports'].keys() if a['exports'][name]!=b['exports'][name]]
        rows[str(path)]=row
        table.append((a,b))
    check(len(rows)==21,'runtime library count')
    return dict(files=rows,exports=sum(len(a['exports']) for a,b in table),
                import_holes=sorted({n for a,b in table for n in b['imports']} & {x for r in rows.values() for x in r['exports_loss']}))
if __name__=='__main__':
    result=collect(Path(sys.argv[1]),Path(sys.argv[2]))
    print(json.dumps(result,indent=2,sort_keys=True))
