#!/usr/bin/env python3
"""Exact 5.3.0.26 inputs, validated against repository metadata and the
installed header digest. No user applications, public keys or user data."""
from pathlib import Path
import json,sys,runpy,hashlib,subprocess,os,shutil
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'board-packages'))
from register import header
d=Path(sys.argv[1]).resolve()
def sha(p):
    with p.open('rb') as src:return hashlib.file_digest(src,'sha256').hexdigest()
def require(ok,msg):
    if not ok:raise ValueError(msg)
for f,h in [('known.tsv','5846596c3654ae5689eaf8e6af403d51a618eeaea9007f86b4740ffc8fd156ad'),
            ('installed.tsv','804a9d738832860dfb6db3977b3cb7e8a9a0b98e1af08c85d462b98cd4bfcbb1')]:
    require(sha(d/f)==h,f)
output=d/'extra';output.mkdir(exist_ok=True)
api=runpy.run_path(str(here.parents[2]/'halium/plan-sailfish-base-upgrade.py'))
release='5.3.0.26'
catalog=api['index_packages'](Path('work/marble-halium/release-'+release),release)
src={tuple(l.split()) for l in (d/'known.tsv').read_text().splitlines()}
observed=[tuple(l.split()) for l in (d/'installed.tsv').read_text().splitlines()]
additional=[r for r in observed if r[:-1] not in src and not r[0].startswith('adaptation-marble-')
            and r[0] not in ('gpg-pubkey','harbour-audio-diagnostic')]
require(len(additional)==32 and len(src)==723 and len(observed)==795,'package baseline')
def get(row):
    name,arch,epoch,v,release,h=row
    package=name+'-'+v+'-'+release+'.'+arch+'.rpm';p=output/package
    if name=='jolla-camera':
        local=Path('work/marble-mainline/release-official-lvm2-v5')/package
        require(header(local)==h,package)
        expected=sha(local);source=str(local)
        if not p.exists():shutil.copyfile(local,p)
    else:
        item=catalog.get((name,arch),{}).get((epoch,v,release))
        if not item:
            print('missing',package,flush=True);return
        expected,source=item
        require(source.startswith('https://releases.jolla.com/'),source)
        if not p.exists():
            temp=output/(package+'.part')
            subprocess.run(['curl','--disable','--limit-rate','1M','-fsSL','--connect-timeout','10','--retry','2','--max-time','120',source,'-o',temp],check=True)
            require(sha(temp)==expected,package)
            temp.replace(p)
    require(sha(p)==expected,p)
    real=header(p)
    print('verified' if real==h else 'header-mismatch',package,real,flush=True)
    return package,dict(source=source,sha256=expected,header=real,observed=h)
got=dict(x for x in map(get,additional) if x)
require(len(got)==32,len(got))
(d/'extra.json').write_text(json.dumps(got,sort_keys=True,indent=2)+'\n')
mismatches=[name for name,r in got.items() if r['header']!=r['observed']]
# No claim of header identity for the developer-mode RPM. Both the
# reviewed official candidate and the installed record are independently pinned.
exception='jolla-developer-mode-0.6.25-1.5.16.jolla.aarch64.rpm'
require(mismatches==[exception],mismatches)
require(got[exception]['sha256']=='80b7a7b9e291a3935cc286332a61adf14590da5519681f3ca6a7bde8e58c3b3e',exception)
require(sha(d/'devmode-live.log')=='d679848f3286ef8c7fc7b024087e369b4e2daaba3730f7e0cdafe62a555215dd',exception)
require(sha(d/'devmode-rpm.log')=='2af58fa5ebeaa5a0da37c0f19562906f01a2690f169fb5cee665258871905f51',exception)
live=(d/'devmode-live.log').read_text()
reconstructed=(d/'devmode-rpm.log').read_text().replace(got[exception]['header'],got[exception]['observed'],1)
require(live==reconstructed,'payload, modes, link targets, dependencies or scriptlets differ')
(d/'extra.sha256').write_text(''.join(v['sha256']+'  extra/'+f+'\n' for f,v in sorted(got.items())))
print('extra_rpm=staged|published=31|local_camera=1|identical_headers=31|header_difference=1')
