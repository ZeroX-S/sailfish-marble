"""Reproducible script and single-file watcher packaging."""
from render import *
import fcntl
sys.path.insert(0,str(here.parent/'release-readiness/als/events'))
import build as phone
def paths(files):
    output={}
    for name,payload in sorted(files.items()):
        if name.endswith('.conf'):
            unit=name.removesuffix('.conf')
            need(unit in unitmap.values(),'service')
            path='/usr/lib/systemd/system/'+unit+'.service.d/85-marble-watch.conf'
            mode=644
        else:
            need(re.fullmatch('[a-z0-9.-]+',name),'name')
            path=prefix+'/'+name
            mode=644 if name.endswith('.sha256') else 755
        need(path not in output,'duplicate')
        output[path]=(name,mode,digest(payload))
    return output
def spec(files):
    listing=[];install=[]
    for path,(name,mode,_) in paths(files).items():
        install.append(f'install -Dm{mode} %{{_sourcedir}}/{name} %{{buildroot}}{path}')
        listing.append(path)
    return (here/'supervision.spec').read_text().replace('INSTALL_LIST','\n'.join(install)).replace('FILE_LIST','\n'.join(listing))
def go(d,slot,binding):
    need(d.name=='supervision-20261219' and re.fullmatch(r'pack[0-9]+',slot) and os.getuid()!=0,'scope')
    api=Path(phone.__file__)
    need(digest(api.read_bytes())=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','runner')
    with api.open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/slot;out.mkdir()
        phone.names=['watch.rpm']
        ext,inner=phone.scripts()
        inner=inner.replace('size=448m','size=48m')
        mf=d.parent/'sensor-events-20261219/build16/inputs.sha256'
        need(digest(mf.read_bytes())=='b36ae39f37ff17132304ff304b532e6f3987fddace839df2ddf52f108600a4c0','tools')
        payload=build(d)
        payload['supervision.spec']=spec(payload).encode()
        items={}
        for row in mf.read_text().splitlines():
            pin,k=row.split('  ')
            if k.startswith('tools/'):
                path=d.parent/'usb-supply-20261219'/k
                need(digest(path.read_bytes())==pin,k)
                items[k]=path
        for k,v in payload.items():
            (out/k).write_bytes(v);items['source/'+k]=out/k
        phone.submit(phone.transport(binding),out,items,ext,inner,here/'pack.sh')
if __name__=='__main__':
    os.umask(0o077)
    go(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
