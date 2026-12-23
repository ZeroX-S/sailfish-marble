#!/usr/bin/env python3
"""Offline snapshot of OS file identities for rollback comparison.
These are builder images only. Omit ephemeral state, RPM data, device nodes,
and any credential databases or home directories."""
from pathlib import Path
import stat,hashlib,os,json,sys,re
root=Path(sys.argv[1]).resolve()
if not re.fullmatch('/var/tmp/marble-kabi[.][A-Za-z0-9]+/integration/(?:revision2/)?lab[0-9]+',str(root)):raise SystemExit(3)
skip={'/proc','/sys','/tmp','/run','/var/lib/rpm','/var/log','/var/tmp','/dev','/root','/home','/etc/ssh','/etc/ssl/private'}
def inventory():
    for dir,sub,files in os.walk(root,followlinks=False):
        p=Path(dir)
        for n in list(sub):
            path=p/n
            if '/'+str(path.relative_to(root)) in skip:sub.remove(n)
            elif path.is_symlink():sub.remove(n);files.append(n)
        for n in sorted(files):
            f=p/n;k='/'+str(f.relative_to(root))
            if any(k.startswith(v) for v in ('/etc/shadow','/etc/gshadow','/etc/passwd-','/etc/group-')):continue
            info=f.lstat()
            if stat.S_ISREG(info.st_mode):h=hashlib.sha256(f.read_bytes()).hexdigest()
            elif stat.S_ISLNK(info.st_mode):h=os.readlink(f)
            else:continue
            yield k,[oct(info.st_mode),info.st_uid,info.st_gid,h]
print(json.dumps(dict(inventory()),sort_keys=True))
