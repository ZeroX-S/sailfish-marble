#!/usr/bin/env python3
"""Reproduce just the DRM files touched by Marble. Never work in a kernel tree."""
from inputs import *
from contextlib import contextmanager
EXPECTED='de22056cc687bdcd46b7e6b4cdb98db61e697fc1e6481813fb46c345023286f4'
OLD='6dd38808c56ddb48a59208a7cfd9d1bec3c06e3f2bed180481485095f69ad6e0'
def patches(d):
    parent,rules=recipes(d)
    base=[(h,n) for h,n in rules if n.endswith('.patch')]
    need(len(base)==60 and [n[:4] for h,n in base]==['%04d'%k for k in range(1,61)],'patches')
    for h,n in base:
        b=(parent/n).read_bytes()
        need(hashlib.sha512(b).hexdigest()==h,n)
        yield n,b
    order=check(main/'release-readiness/kernel/rebuild/patch-order.sha256',EXPECTED).decode()
    names=[row.split() for row in order.splitlines() if 'dpu-sde-7.2.8/' in row]
    need(len(names)==12,'DPU')
    for h,n in names:
        yield n,check(main/n,h)
def apply(root,b,targets,reverse=False):
    root=root.resolve()
    env={'PATH':os.environ['PATH'],'LC_ALL':'C','GIT_CONFIG_NOSYSTEM':'1','GIT_CONFIG_GLOBAL':os.devnull,
         'GIT_CEILING_DIRECTORIES':str(root.parent)}
    cmd=['git','apply','--whitespace=nowarn']+(['-R'] if reverse else [])+['--include='+p for p in targets]
    for arg in (['--check'],[]):
        p=subprocess.run(cmd+arg,input=b,cwd=root,env=env,stderr=subprocess.PIPE,timeout=5)
        need(p.returncode==0,p.stderr[:520])
def snapshot(root):
    return {x.relative_to(root).as_posix():sha(x.read_bytes()) for x in sorted(root.rglob('*')) if x.is_file()}
def populate(d,root):
    pristine=json.loads(check(d/'pristine.json',PIN).decode())
    need(set(pristine)==set(FILES),'file list')
    for key,h in pristine.items():
        dest=root/key
        dest.parent.mkdir(parents=True,exist_ok=True)
        with dest.open('xb') as stream:stream.write(check(d/'pristine'/key,h))
    keys=set(FILES+[PANEL])
    rows={}
    for name,raw in patches(d):
        actual=sorted({s.decode() for s in re.findall(rb'^\+\+\+ b/(\S+)',raw,re.M)} & keys)
        if not actual:continue
        before={k:sha((root/k).read_bytes()) for k in actual if (root/k).exists()}
        if name.startswith('dpu-sde-7.2.8/0009-'):
            need(check(d.parent/'strict-halium/m16t-physical-reference/reconstructed-board'/PANEL,OLD)==(root/PANEL).read_bytes(),'pre-0009 archive')
        apply(root,raw,actual)
        need(all(sha((root/k).read_bytes())!=before.get(k) for k in actual),name)
        rows[name]=actual
    after=snapshot(root)
    need(set(after)==keys and after[PANEL]=='cd22ad4fcdeb6148d982ca451ea8318bd176bbd5e906abe35b74755a6b025d9f','source consistency')
    need(len(rows)==14,'4 pmaports + 10 DPU')
    return {'base':after,'patches':rows,'apkbuild_patches':60,'project_dpu':12}
@contextmanager
def temp_base(d):
    with tempfile.TemporaryDirectory(prefix='marble-mode-') as tree:
        root=Path(tree)
        yield root,populate(d,root)
PIN='28fa8217c33fda083ada364b5cdfa7eb9fbb9b033c635750ba550b5eda4abcd9'
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(os.getuid()!=0 and d.name=='display-rates-20261219','workspace')
    if sys.argv[1]=='--save':
        root=d/'baseline'
        root.mkdir()
        data=populate(d,root)
    else:
        need(sys.argv[1]=='--verify','--save|--verify DIR')
        with temp_base(d) as (root,data):need(snapshot(d/'baseline')==data['base'],'archive')
    print(json.dumps(data,sort_keys=True,indent=2))
