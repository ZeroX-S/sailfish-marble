"""Exercise the actual initrd BusyBox helpers on synthetic, isolated tmpfs."""
from derive import *
import fcntl, shlex, tempfile
from build import tool
from bundle import BB
def controls(d,data):
    out=io.BytesIO()
    with tarfile.open(fileobj=out,mode='w:',format=tarfile.PAX_FORMAT) as t:
        def entry(p,m,b=b'',kind=tarfile.REGTYPE,to=''):
            item=tarfile.TarInfo(p)
            item.mode=m;item.size=len(b);item.type=kind;item.linkname=to
            t.addfile(item,io.BytesIO(b))
        targets=links(d)
        parents={str(p) for name in [*data,*targets] for p in Path(name).parents}
        parents.update(['/run','/sys','/home','/proc','/dev'])
        for n in sorted(parents):
            entry('marble-trial9'+n,0o755,kind=tarfile.DIRTYPE)
        entry('parent-only',0o600,b'no exposure\n')
        for name,(mode,body) in sorted(data.items()):
            entry('marble-trial9'+name,mode,body)
        for name,target in sorted(targets.items()):
            entry('marble-trial9'+name,0o777,kind=tarfile.SYMTYPE,to=target)
    return out.getvalue()

def inputs(d):
    data=payload(d)
    args=cmdline(d);plain=args.removesuffix(ARGS)
    items={'busybox':checked(d.parent/'early-log-20261219/staged/busybox',BB),
           'controls.tar':controls(d,data),'guard':guard(d,data).encode(),'init.preview':render(d,data),
           'cmdline':args+b'\n','bootargs':args+b'\0','view.sh':(HERE/'view.sh').read_bytes(),'lab.sh':(HERE/'lab.sh').read_bytes()}
    for name,key in [('cmdline','cmdline'),('bootargs','bootargs'),('init.preview','init'),('guard','guard')]:
        need(items[name]==(d/'derived'/key).read_bytes(),key)
    for name,b in [('stock',plain),('double',args+ARGS),('disabled',args[:-1]+b'0'),
                   ('separator',plain+b' --'+ARGS),('charge',args+b' androidboot.mode=charger')]:
        items['samples/'+name]=b+b'\n'
    for name,magic,state,flag in [('clean',0x53,1,0xc2),('magic',0,1,0xc2),('error',0x53,3,0xc2),('replay',0x53,1,0xc6)]:
        b=bytearray(2048);b[1080:1084]=bytes([magic,239,state,0]);b[1120]=flag
        items['samples/'+name]=bytes(b)
    items['samples/short']=bytes(1100)
    manifest=''.join(sha(b)+'  '+k+'\n' for k,b in sorted(items.items())).encode()
    items['SHA256SUMS']=manifest
    cmd=(HERE.parent/'early-log/invoke.sh').read_text().replace('MANIFEST_PIN',sha(manifest)).replace('mbl-window','mbl-pair9')
    cmd=cmd.replace('timeout -k 2 28','timeout -k 2 52')
    for blob in (cmd.encode(),items['lab.sh'],items['view.sh']):
        subprocess.run(['sh','-n'],input=blob,timeout=3,check=True)
    return cmd,items

def run(d,name,binding):
    need(re.fullmatch('ram[0-9]+',name),'run name')
    cmd,items=inputs(d)
    m=tool()
    with Path(m.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        dest=d/name;dest.mkdir()
        (dest/'invoke.sh').write_text(cmd)
        for key in ('lab.sh','view.sh','SHA256SUMS','guard'):
            (dest/key).write_bytes(items[key])
        with tempfile.TemporaryDirectory(dir=dest) as tmp:
            parts={}
            for k,b in items.items():
                f=Path(tmp)/k;f.parent.mkdir(parents=True,exist_ok=True)
                f.write_bytes(b);parts[k]=f
            p=m.send_paced(m.transport(binding)+[shlex.join(['sh','-c',cmd])],parts,dest)
        s=(p.stdout+p.stderr).decode(errors='replace')+'exit='+str(p.returncode)+'\n'
        (dest/'run.log').write_text(s)
        print(s)
        need(p.returncode==0,'isolated run')
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==5 and sys.argv[1]=='--ram-test','--ram-test DIR ramN binding')
    run(Path(sys.argv[2]).absolute(),sys.argv[3],Path(sys.argv[4]))
