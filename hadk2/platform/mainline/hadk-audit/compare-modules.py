#!/usr/bin/env python3
"""Check every shipped .ko digest plus the currently loaded GNU build IDs."""
import json,sys,tarfile,hashlib,re
from pathlib import Path
archive,log=map(Path,sys.argv[1:])
def digest(b):return hashlib.sha256(b).hexdigest()
assert digest(archive.read_bytes())=='8258fd28da0cbe2eff221e434ae6b32971937c952eaba07bbcd2b46cf76adc9d'
lines=log.read_text().splitlines()
assert lines[0].startswith('boot=') and lines[-1]=='end_'+lines[0]
files={path:sha for sha,path in (s.split('  ',1) for s in lines if re.match('^[0-9a-f]{64}  ',s))}
installed={f[2:]:h for f,h in files.items() if f.startswith('./')}
other={f:h for f,h in files.items() if not f.startswith('./')}
modules={row[1]:row[3] for line in lines if (row:=line.split('|'))[0]=='loaded' and row[2]=='Live'}
owned={l.split(' ')[0].split('7.2.8/')[1] for l in lines if l.startswith('/lib/modules/')}
known={}
shipped={}
with tarfile.open(archive,'r|*') as tar:
    for f in tar:
        if not f.isfile() or not f.name.endswith('.ko'): continue
        data=tar.extractfile(f).read()
        path=f.name.split('7.2.8/',1)[1]
        assert path not in shipped
        shipped[path]=digest(data)
        # Match the full note including owner, type, name and ID against a
        # released ELF, not just a filename shared by different module builds.
        k=bytes.fromhex('040000001400000003000000474e5500')
        pos=data.find(k)
        if pos>=0 and installed.get(path)==shipped[path]:
            known[data[pos:pos+36].hex()]=path
extra=log.parent/'live-notes.log'
by_path={}
if extra.exists():
    for l in extra.read_text().splitlines():
        if l.startswith('note|'):
            _,path,tag=l.split('|')
            if path in other:by_path.setdefault(tag,[]).append(path)
rows=[]
for name,tag in sorted(modules.items()):
    cand=known.get(tag)
    copies=by_path.get(tag,[])
    rows.append(dict(module=name,build_id=tag[32:],matched_release=cand,matching_other_paths=copies))
out=dict(archived=len(shipped),installed=len(installed),missing=sorted(set(shipped)-set(installed)),extra=sorted(set(installed)-set(shipped)),
         changed=sorted(k for k,h in shipped.items() if k in installed and installed[k]!=h),
         identical=sum(installed.get(k)==v for k,v in shipped.items()),rpm_owned=len(owned&set(installed)),
         loaded=len(rows),matched_release=sum(bool(r['matched_release']) for r in rows),
         other_only=sum(bool(r['matching_other_paths']) and not r['matched_release'] for r in rows),
         unmatched=[r['module'] for r in rows if not r['matched_release'] and not r['matching_other_paths']],modules=rows)
print(json.dumps(out,indent=2))
