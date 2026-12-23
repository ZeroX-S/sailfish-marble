#!/usr/bin/env python3
"""Restore the recorded generated files in a disposable *offline* root after an
RPM uninstall. No use on active installations or other system roots."""
import hashlib,stat,os,re,sys,json,shutil
from pathlib import Path
root=Path(sys.argv[1]).resolve()
phase=sys.argv[2]
def require(v,m):
    if not v:raise ValueError(m)
require(re.fullmatch('/var/tmp/marble-kabi[.][A-Za-z0-9]+/integration/(?:revision2/)?lab[0-9]+',str(root)) and
        os.geteuid()==0 and os.getppid()==1 and (root/'run/guest.sh').exists(),root)
reports=root.parent/'reports'
mode='legacy' if phase in ('legacy','downgrade') else 'prepare'
prior=reports/(root.name+'-'+mode)
now=reports/(root.name+'-'+phase)
saved=root.parent/'backup'/(root.name+'-'+mode)
policy='/etc/sailjail/permissions/Base.permission'
generated={policy,'/etc/dconf/db/vendor','/etc/dconf/db/vendor-variant','/var/cache/ldconfig/aux-cache'}
def identity(p):
    r=p.lstat()
    require(stat.S_ISREG(r.st_mode) and r.st_nlink==1 and r.st_uid==0,p)
    return [oct(r.st_mode),r.st_uid,r.st_gid,hashlib.sha256(p.read_bytes()).hexdigest()]
def ordinary(k):
    p=root/k[1:]
    require(p==p.resolve(),p)
    return p
before=json.loads((prior/'snapshot.json').read_text())
if phase==mode:
    saved.mkdir(mode=0o700,parents=True)
    for k in generated:
        src=ordinary(k);dest=saved/src.name
        require(identity(src)==before[k],src)
        shutil.copy2(src,dest)
        require(identity(dest)==before[k],dest)
else:
    after=json.loads((now/'raw.json').read_text())
    require(after.keys()==before.keys(),sorted(after.keys()^before.keys())[:20])
    changed=sorted(k for k in after if after[k]!=before[k])
    (now/'changes.json').write_text(json.dumps(changed,indent=2)+'\n')
    require(set(changed)<=generated,changed[:18])
    require((prior/('prepared.tsv' if mode=='prepare' else 'legacy.tsv')).read_bytes()==(now/'returned.tsv').read_bytes(),'package mismatch')
    for k in changed:
        p=ordinary(k);src=saved/p.name
        require(identity(p)==after[k] and identity(src)==before[k],k)
        if k==policy:require(p.read_bytes()==src.read_bytes()+b'\n','unexpected Sailjail change')
    for k in changed:
        dest=ordinary(k);src=saved/dest.name
        shutil.copy2(src,dest)
        require(identity(dest)==before[k],k)
        print('rollback_generated='+k)
