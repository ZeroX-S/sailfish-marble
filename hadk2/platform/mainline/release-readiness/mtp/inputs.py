#!/usr/bin/env python3
"""Fetch only the matching 5.3.0.26 headers. Do not install anything."""
from pathlib import Path
import runpy,hashlib,json,subprocess,sys
here=Path(__file__).resolve().parent
d=Path(sys.argv[1]).resolve()
out=d/'headers';out.mkdir(exist_ok=True)
api=runpy.run_path(str(here.parents[2]/'halium/plan-sailfish-base-upgrade.py'))
release='5.3.0.26'
catalog=api['index_packages'](Path('work/marble-halium/release-'+release),release)
files={}
for pkg in ['systemd','libdsme','sailfish-access-control','ssu-sysinfo','kmod','dbus','glib2','glibc','kernel-headers']:
    name=pkg+('-devel' if pkg!='kernel-headers' else '')
    if (name,'aarch64') not in catalog and pkg=='kernel-headers':continue
    [(version,(h,url))]=catalog[name,'aarch64'].items()
    if not url.startswith('https://releases.jolla.com/') or not url.endswith('.rpm'):raise ValueError(url)
    f=out/url.rsplit('/',1)[1]
    if not f.exists():
        subprocess.run(['curl','-fsSL','--retry','2','--max-time','90','-o',f,url],check=True)
    if hashlib.sha256(f.read_bytes()).hexdigest()!=h:raise ValueError(name)
    files[f.name]=dict(source=url,sha256=h,version=version)
    print(f.name,flush=True)
(d/'headers.json').write_text(json.dumps(files,sort_keys=True,indent=2)+'\n')
(d/'headers.sha256').write_text(''.join(f"{meta['sha256']}  headers/{name}\n" for name,meta in files.items()))
