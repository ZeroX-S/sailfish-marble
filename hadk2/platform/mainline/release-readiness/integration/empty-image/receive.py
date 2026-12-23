"""Stage exactly one pinned distribution set in volatile storage. No package installation."""
from pathlib import Path
import os,time,sys,io,json,tarfile,select,hashlib,subprocess,shlex,fcntl,re
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'trial'))
from material import need,sha,checked
from derive import cmdline
from build import tool
PIN='72c35227ef5596e251d1680b05168557803634787c9a60f83818dedd6c18881d'
CLEAN='435c09dbf190b96a1fbe2257121619deeae360dc2310b649b3bc1b12b2ac456c'
RATE=1048576
LIVE='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def directory(d):
    need(os.getuid()!=0 and d==d.resolve(strict=True) and d.name=='empty-image-20261219' and d.stat().st_mode&0o077==0,'private workspace')
    return d.parent/'paired-trial-20261219'
def recipe(d):
    t=directory(d)
    root=t/'clean-inputs'
    meta=json.loads(checked(t/'clean.json',CLEAN))
    records=json.loads(checked(root/'inventory.json',PIN))['assembly']
    files={};packages={}
    for k in ('board.lst','core.lst','extras.lst','expected.tsv','SHA256SUMS'):
        files[k]=checked(root/k,meta['inputs'][k])
    for r in records:
        path=d.parent/r['relative'];h=r['sha256']
        need(path.is_file() and path==path.resolve() and path.is_relative_to(d.parent),'local source')
        need(path.stat().st_size==r['bytes'] and r['bytes']<70000000,'input length')
        key='data/'+h+'.rpm'
        need(re.fullmatch('[a-f0-9]{64}',h) and key not in packages,key)
        packages[key]=path
    need(len(packages)==795 and sum(p.stat().st_size for p in packages.values())==552419972,'package set')
    need(files['SHA256SUMS']==''.join(k[5:-4]+'  '+k+'\n' for k in packages).encode(),'package digests')
    files['inputs.sha256']=''.join(sha(v)+'  '+k+'\n' for k,v in sorted(files.items())).encode()
    text=(here/'admit.sh').read_text()+(here/'receive.sh').read_text().replace('PIN_INPUT',sha(files['inputs.sha256']))
    subprocess.run(['sh','-n'],input=text.encode(),timeout=3,check=True)
    return packages,files,text

class Pace:
    def __init__(self,fd):
        self.fd=fd
        os.set_blocking(fd,False)
        self.total=0
        self.start=time.monotonic()
        self.token=hashlib.sha256()
    def write(self,b):
        self.token.update(b)
        v=memoryview(b)
        while v:
            need(time.monotonic()-self.start<907,'staging deadline')
            if not select.select([],[self.fd],[],1)[1]:continue
            try:n=os.write(self.fd,v[:65536])
            except BlockingIOError:continue
            need(n>0 and self.total+n<=555000000,'stream length')
            v=v[n:]
            prev=self.total
            self.total+=n
            if self.total>>26!=prev>>26:print('input_mib=',self.total>>20,flush=True)
            time.sleep(n/RATE)
        return len(b)

class Source:
    def __init__(self,handle):self.handle=handle;self.h=hashlib.sha256()
    def read(self,n):
        part=self.handle.read(n);self.h.update(part);return part

def stream(d,name,binding):
    need(re.fullmatch(r'input[0-9]+',name),'run')
    packages,files,text=recipe(d)
    target=d/name;target.mkdir()
    (target/'invoke.sh').write_text(text)
    (target/'inputs.sha256').write_bytes(files['inputs.sha256'])
    driver=tool()
    with Path(driver.__file__).open('rb') as lock,(target/'run.log').open('xb') as log:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        args=driver.transport(binding)+[shlex.join(['sh','-c',text])]
        with subprocess.Popen(args,stdin=subprocess.PIPE,stdout=log,stderr=subprocess.STDOUT,bufsize=0) as proc:
            sink=Pace(proc.stdin.fileno())
            try:
                with tarfile.open(fileobj=sink,mode='w|',bufsize=65536,format=tarfile.USTAR_FORMAT) as tar:
                    for k in sorted([*packages,*files]):
                        entry=tarfile.TarInfo(k);entry.mode=0o600
                        if k in files:
                            entry.size=len(files[k]);tar.addfile(entry,io.BytesIO(files[k]))
                        else:
                            path=packages[k];entry.size=path.stat().st_size
                            with path.open('rb') as f:
                                src=Source(f);tar.addfile(entry,src)
                                need(src.h.hexdigest()==k[5:-4],k)
                proc.stdin.close()
                elapsed=time.monotonic()-sink.start
                record=dict(total=sink.total,elapsed=round(elapsed,2),sha256=sink.token.hexdigest(),rpm_sha256_checks=len(packages),limit=RATE)
                (target/'transfer.json').write_text(json.dumps(record,sort_keys=True)+'\n')
                print(record,flush=True)
                rc=proc.wait(timeout=142)
            except BrokenPipeError:rc=proc.wait(timeout=18) or 94
            except BaseException:
                if proc.poll() is None:proc.kill()
                raise
            log.write(f'phone_exit={rc}\n'.encode())
    return rc
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).absolute()
    if sys.argv[1]=='--check':
        pkgs,files,script=recipe(d)
        print(len(pkgs),len(files),len(script),sha(files['inputs.sha256']))
    else:
        need(sys.argv[1]=='--stage-inputs' and len(sys.argv)==5,'--stage-inputs DIR inputN binding')
        sys.exit(stream(d,sys.argv[3],Path(sys.argv[4])))
