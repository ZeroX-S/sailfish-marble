#!/usr/bin/env python3
"""Isolated temperature lifecycle on the existing ARM64 system."""
from pathlib import Path
import os,sys,re,hashlib,fcntl,tarfile,io,subprocess,shlex
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parents[2]/'als/events'))
import build
def need(x,s):
    if not x:raise ValueError(str(s))
def sha(b):return hashlib.sha256(b).hexdigest()
def verified(p,h):
    b=p.read_bytes();need(not p.is_symlink() and sha(b)==h,p);return b
OBSERVER='7c383b5c841016c065de7a3e45784153f68f7905ebd15e4ef277e74a39049919'
def assemble(d,out,mode,observer=None):
    need(mode in ('quick','expiry','fixed','post','repair'),'mode')
    old=verified(d.parent/'integration-20261219/monitor/check.tar','9cfba2bc73e3c91c4417defc2eb23b9d40bf16aee28a5db4b248af047032147e')
    with tarfile.open(fileobj=io.BytesIO(old)) as t:
        drop=t.extractfile('drop').read()
    need(sha(drop)=='782d382dcd75dbda40c452b3cccc245969ec22f7f965a2e64351be316f049191','drop')
    (out/'drop').write_bytes(drop)
    parts={'drop':out/'drop'}
    for name in ('enter.sh','query'):
        p=out/name;p.write_bytes((here/name).read_bytes());parts[name]=p
        subprocess.run(['sh','-n',str(p)],check=True)
    need((mode in ('fixed','repair'))==(observer is not None),'package input')
    if observer:
        verified(observer,OBSERVER)
        parts['observer.so']=observer
    if mode in ('post','repair'):
        from sustain import extend
        extend(d,out,mode,parts)
    receipt=out/'receipt'
    receipt.write_text(''.join(build.digest(p)+'  '+name+'\n' for name,p in sorted(parts.items())))
    parts['receipt']=receipt
    cmd=(here/'phone.sh').read_text().replace('PIN  receipt',build.digest(receipt)+'  receipt')
    if mode in ('post','repair'):
        cmd=cmd.replace('timeout -k 2 125','timeout -k 2 168')
        if mode=='repair':
            cmd=cmd.replace('sha256sum -c receipt','sha256sum -c receipt\n'+(here/'stage-pair.sh').read_text())
    subprocess.run(['sh','-n'],input=cmd,text=True,check=True)
    (out/'phone.sh').write_text(cmd)
    return cmd,parts
def run(d,slot,mode,binding,observer=None):
    with Path(build.__file__).open('rb') as f:
        fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/slot;out.mkdir()
        script,parts=assemble(d,out,mode,observer)
        argv=build.transport(binding)+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','3','182','taskset','-c','0','nice','-n','19','sh','-c',script,'power-session',mode])]
        original=build.send_paced.__globals__
        # One small transfer, keep its timeout bound separate from the timed probe.
        import inspect
        fn=inspect.getsource(build.send_paced)
        need(fn.count('proc.wait(timeout=106)')==1 and build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','paced transport')
        local={}
        exec(fn.replace('proc.wait(timeout=106)','proc.wait(timeout=194)'),original,local)
        result=local['send_paced'](argv,parts,out)
        log=(result.stdout+result.stderr).decode(errors='replace')+f'phone_exit={result.returncode}\n'
        (out/'trial.log').write_text(log)
        print(log[-2700:])
        return result.returncode
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(len(sys.argv)==5 and d.name=='power-session-20261219' and os.getuid()!=0 and re.fullmatch('run[0-9]+',sys.argv[3]),'MODE DIR runN binding')
    mode=sys.argv[1]
    sys.exit(run(d,sys.argv[3],mode,Path(sys.argv[4]),d/'build1/observer.so' if mode in ('fixed','repair') else None))
