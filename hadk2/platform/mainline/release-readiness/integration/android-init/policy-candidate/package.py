#!/usr/bin/env python3
"""Private comparison fixture. Default is offline. The full v10 policy remains separate."""
from pathlib import Path
import fcntl, json, os, re, runpy, sys, subprocess
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[7]
WORK=ROOT/'work/marble-mainline'
REF=WORK/'android-init-20261219'
OUT=REF/'recovery'
source=runpy.run_path(str(HERE.parent/'plan.py'))
recipe=runpy.run_path(str(HERE.parent/'delivery/recipe.py'))
need,sha,checked=recipe['need'],recipe['sha'],recipe['checked']
RPM='f7fc67d1004d64c04aa2f15512d828d7156bada08bb7723e1450b99b7bf98eac'
PKG='adaptation-marble-init-policy-candidate-0.1-1.hadk2.1.aarch64|e5f64edb1e22d733c83da86a61b1af82aeac598a'
PREFIX='/usr/share/marble-init-policy-candidate'
def materials():
    need(os.getuid()!=0 and OUT.resolve()==OUT and OUT.stat().st_mode&0o077==0,'private directory')
    checked(HERE/'candidate.spec','1bcca0f4604a8c03b312ebcf269e711bfbb47a4bacff1ac03790ea88389a5703')
    checked(HERE/'pack.sh','001d4feb7de447796c98d4837b5bb982a34651e4ca19160a142b4e79c5cfad50')
    original,meta=source['results'](REF)
    original['changes.json']=(json.dumps(meta,sort_keys=True,indent=2)+'\n').encode()
    need(len(original)==11 and {str(p.relative_to(REF/'candidate')) for p in (REF/'candidate').rglob('*') if not p.is_dir()}==original.keys(),'candidate inventory')
    for n,b in original.items():need(checked(REF/'candidate'/n,sha(b))==b,n)
    return {**original,'SHA256SUMS':recipe['digests'](original)}
def artifact(dest):
    data=materials()
    rpm=dest/'candidate.rpm'
    checked(rpm,RPM)
    log=(dest/'build.log').read_text()
    for line in ['package='+PKG,'candidate.rpm: digests OK','returned=candidate.rpm',RPM+'  candidate.rpm',
           'scriptlets=0|triggers=0|activation=0|system_paths=0','private_build_cleaned=yes|rc=0','exit=0']:
        need(log.splitlines().count(line)==1,line)
    need(log.endswith('exit=0\n'),'return')
    expected={PREFIX+'/'+k:('100644',sha(b)) for k,b in data.items()}
    for n in list(expected):
        parent=Path(n).parent
        while parent!=Path(PREFIX).parent:
            expected[str(parent)]=('40755','')
            parent=parent.parent
    rows=re.findall(r'^file=([^|]+)\|(\d+)\|([0-9a-f]*)$',log,re.M)
    need(len(rows)==len(expected) and {n:(m,h) for n,m,h in rows}==expected,'path, mode or checksum')
    members=subprocess.check_output(['bsdtar','-tf',rpm],text=True,timeout=5).splitlines()
    need(sorted(members)==sorted('.'+x for x in expected),'RPM members')
    for k,b in data.items():
        need(subprocess.check_output(['bsdtar','-xOf',rpm,'.'+PREFIX+'/'+k],timeout=5)==b,k)
    return rpm
def package(tag,binding):
    need(re.fullmatch('build[2-9][0-9]*',tag),'new buildN')
    inputs=materials()
    parts=recipe['tools'](WORK/'init-delivery-20261219')
    build,_,_=recipe['runner']()
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        build.names=['candidate.rpm']
        cmd,inner=build.scripts()
        inner=inner.replace('size=448m','size=48m')
        need('for file in candidate.rpm;do' in cmd and 'cp "$t/build/candidate.rpm" .' in inner,'return contract')
        dest=OUT/tag
        dest.mkdir()
        for k,b in inputs.items():
            p=dest/'payload'/k
            p.parent.mkdir(parents=True,exist_ok=True)
            p.write_bytes(b)
            parts['source/payload/'+k]=p
        parts['source/candidate.spec']=HERE/'candidate.spec'
        build.submit(build.transport(binding),dest,parts,cmd,inner,HERE/'pack.sh')
        artifact(dest)
if __name__=='__main__':
    os.umask(0o077)
    if len(sys.argv)==1:print(sha(artifact(OUT/'build1').read_bytes()))
    elif len(sys.argv)==4 and sys.argv[1]=='--private-build':package(sys.argv[2],Path(sys.argv[3]))
    else:raise ValueError('[--private-build buildN BINDING]')
