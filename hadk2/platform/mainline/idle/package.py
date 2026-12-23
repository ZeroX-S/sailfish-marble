"""Create only the current std19 startup override, without installing it."""
from derive import *
import fcntl
def package(d,n,binding,payload=None,recipe="pack.sh",output="events.rpm"):
    require(re.fullmatch('pack[0-9]+',n) and os.getuid()!=0 and d.name=='live-graphics-20261219','label')
    api=here.parent/'release-readiness/als/events/build.py'
    require(digest(api.read_bytes())=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','builder')
    sys.path.insert(0,str(api.parent))
    import build
    build.names=[output]
    cmd,body=build.scripts();body=body.replace('size=448m','size=48m')
    dest=d/n;dest.mkdir()
    files={}
    index=d.parent/'sensor-events-20261219/build16/inputs.sha256'
    require(digest(index.read_bytes())=='b36ae39f37ff17132304ff304b532e6f3987fddace839df2ddf52f108600a4c0','tools')
    for line in index.read_text().splitlines():
        h,key=line.split()
        if key.startswith('tools/'):
            path=d.parent/'usb-supply-20261219'/key
            require(digest(path.read_bytes())==h,key)
            files[key]=path
    require(len(files)==5 and sum(f.stat().st_size for f in files.values())<1100000,'package tools')
    if payload is None:
        payload={'ims-events.sh':render(d).encode(),'ims-events.spec':(here/'ims-events.spec').read_bytes(),
                   '80-marble-events.conf':(here/'80-marble-events.conf').read_bytes()}
    for key,b in payload.items():
        (dest/key).write_bytes(b);files['source/'+key]=dest/key
    with api.open('rb') as fp:
        fcntl.flock(fp,fcntl.LOCK_EX|fcntl.LOCK_NB)
        build.submit(build.transport(binding),dest,files,cmd,body,here/recipe)
if __name__=='__main__':
    os.umask(0o077)
    package(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
