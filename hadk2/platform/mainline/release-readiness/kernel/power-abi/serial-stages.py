#!/usr/bin/env python3
"""Prepare single-job copies of four pinned recipes without executing a build."""
import hashlib,json,os,re,subprocess,sys,tempfile
from pathlib import Path
HERE=Path(__file__).resolve().parent
PINS={
    'rebuild/build.sh':('074fe5902f0126f6293e02008d95d1ed9ec0793f999a4e397b2fcefaf2f2e54d','4',0),
    'rebuild/objects.sh':('eb448bd46f62bfda08fb84081cef9ed1c8eaffa98c150b04e08ed28c5221f495','2',0),
    'rebuild/assemble.sh':('6e3edb46776eaa716545682faadd443317b8b05d6d9db84a71cfc4c21ba99088','4',1),
    'power-abi/rebuild.sh':('9a1120e01aecb3f50c7f823f3bf2cfcd102170b4859d4890f0237d78d99a468b','4',1)}
def need(ok,message):
    if not ok:raise ValueError(str(message))
def adapt(name,src):
    checksum,jobs,unpack=PINS[name]
    need(hashlib.sha256(src).hexdigest()==checksum,name)
    before=src.decode()
    need(before.count(' -j'+jobs)==1 and before.count(' -P4')==unpack,'parallel flags')
    after=before.replace(' -j'+jobs,' -j1').replace(' -P4',' -P1')
    need(not re.search(r' -(?:j|P)(?!1\b)|--jobs',after),name)
    need(after.replace(' -j1',' -j'+jobs).replace(' -P1',' -P4')==before,'unexpected recipe change')
    subprocess.run(['bash','-n'],input=after,text=True,check=True,timeout=3)
    return after.encode()
def prepare(scratch):
    need(scratch.is_dir() and not scratch.is_symlink(),'new build directory')
    for f in ('linux','obj','power-abi/obj','steps.sh','release-tree','object-work','power-abi/release-tree'):
        need(not os.path.lexists(scratch/f),'non-empty workspace '+f)
    planned={}
    for name in PINS:
        path=scratch/name
        need(path.resolve()==path and path.is_file() and path.stat().st_nlink==1,'unexpected file '+name)
        planned[name]=adapt(name,path.read_bytes())
    for name,data in planned.items():
        (scratch/name).write_bytes(data)
    return {name:hashlib.sha256(data).hexdigest() for name,data in planned.items()}
def selftest():
    with tempfile.TemporaryDirectory() as td:
        tmp=Path(td).resolve()
        for name in PINS:
            path=tmp/name
            path.parent.mkdir(exist_ok=True)
            data=(HERE.parent/name).read_bytes()
            path.write_bytes(data)
            try:adapt(name,data+b'\n')
            except ValueError:pass
            else:raise ValueError(name)
        (tmp/'obj').mkdir()
        try:prepare(tmp)
        except ValueError:pass
        else:raise ValueError('partial tree accepted')
        (tmp/'obj').rmdir()
        updated=prepare(tmp)
        try:prepare(tmp)
        except ValueError:pass
        else:raise ValueError('second invocation accepted')
    return dict(mode='scratch-files-only',kernel_invoked=False,make_jobs=1,xargs_jobs=1,
                changed_only_parallelism=True,negative_tests=6,staged_sha256=updated)
if __name__=='__main__':
    if sys.argv[1:]==['--check']:
        report=selftest()
    elif len(sys.argv)==3 and sys.argv[1]=='--prepare':
        dest=Path(sys.argv[2])
        need(sys.platform=='linux' and os.getuid()!=0 and re.fullmatch(r'/var/tmp/marble-recipe\.[A-Za-z0-9]{8}',str(dest)),dest)
        need(dest.resolve()==dest and dest.stat().st_uid==os.getuid() and dest.stat().st_mode&0o077==0,'private scratch')
        report=prepare(dest)
    else:sys.exit('usage: serial-stages.py --check | --prepare NEW_SCRATCH')
    print(json.dumps(report,sort_keys=True,indent=2))
