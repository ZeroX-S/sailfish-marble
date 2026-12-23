#!/usr/bin/env python3
"""Map the v10 package to the 795-input clean distribution. Bounded transfer only."""
from volatile import base, original, e
from transaction import material, INITIAL, LAST, V9, V10, OLD, NEW, ID, trial, checked, sha, need, edit
from pathlib import Path
import json, sys,os,re,subprocess,contextlib
import receive,assemble

@contextlib.contextmanager
def use(mod,**kw):
    # Scope the supplied recipes to one synchronous call of the shared sender.
    old={name:getattr(mod,name) for name in kw}
    try:
        for k,v in kw.items():setattr(mod,k,v)
        yield
    finally:
        for k,v in old.items():setattr(mod,k,v)
def admit(script):
    # Continue using the original receiver limits and protection checks.
    return edit(script,INITIAL,LAST).replace('/marble-trial9;do',
              '/marble-trial9 /marble-trial10 /run/mbl-estage.* /run/mbl-image10.*;do')
def get(d):
    need(d.name=='halium-loops-20261219' and os.getuid()!=0 and d.stat().st_mode&0o077==0,'session')
    p=original(d)
    packages,files,cmd=receive.recipe(p)
    old_pin=sha(files.pop('inputs.sha256'))
    f=d/'pack1/policy.rpm'
    prev='data/'+V9+'.rpm'
    updated='data/'+V10+'.rpm'
    need(packages[prev].stat().st_size==42313 and len(checked(f,V10))==43722,'new RPM')
    packages={updated if k==prev else k:f if k==prev else v for k,v in packages.items()}
    files['board.lst']=edit(files['board.lst'],V9.encode(),V10.encode())
    token=b'1.hadk2.9\t'+OLD.encode()
    files['expected.tsv']=edit(files['expected.tsv'],token,b'1.hadk2.10\t'+NEW.encode())
    files['SHA256SUMS']=edit(files['SHA256SUMS'],(V9+'  '+prev).encode(),(V10+'  '+updated).encode())
    need(files['SHA256SUMS']==''.join(k[5:-4]+'  '+k+'\n' for k in packages).encode(),'ordered package set')
    need(sum(q.stat().st_size for q in packages.values())==552421381 and len(packages)==795,'input size')
    allpkgs=sum((files[k+'.lst'].decode().splitlines() for k in ['core','extras','board']),[])
    need(len(allpkgs)==len(set(allpkgs))==795 and set(allpkgs)=={x[5:] for x in packages},'coverage')
    files['inputs.sha256']=assemble.sha_lines(files)
    cmd=admit(cmd.replace(old_pin,sha(files['inputs.sha256'])))
    cmd=cmd.replace('mbl-clean9','mbl-clean10')
    need(cmd.count(sha(files['inputs.sha256']))==2 and cmd.count('mbl-clean10')==3,'cache')
    subprocess.run(['sh','-n'],input=cmd.encode(),check=True)
    return packages,files,cmd
def cache(d):
    data=(d/'input1/run.log').read_text()
    path,=re.findall(r'^input=(mbl-clean10[.][a-zA-Z0-9]{8})$',data,re.M)
    need(data.startswith('boot='+material.OBSERVED+'|container=1445\n') and
         data.endswith('result=0|cache=1\nphone_exit=0\n') and data.count(LAST+'  -')==2,'receiver identity')
    return path
def clear(d):
    packages,files,cmd=get(d)
    path=cache(d)
    need((d/'input1/invoke.sh').read_text()==cmd and (d/'input1/inputs.sha256').read_bytes()==files['inputs.sha256'],'session pins')
    body=(e/'clear.sh').read_text().replace('mbl-clean9','mbl-clean10').replace('mbl-image9','mbl-image10')
    body=body.replace('CACHE_ID',path).replace('INPUT_HASH',sha(files['inputs.sha256']))
    body=edit(body,'for x in /run/mbl-image10.*;do','for x in /run/mbl-image10.* /run/mbl-estage.*;do')
    body+='\n'+(e/'requirements.sh').read_text()+'\n'+(trial/'post.sh').read_text()
    body+='\n'+(trial.parents[2]/'parity/probe-preserved-audio11.sh').read_text()
    body+="""
for p in /run/mbl-rpm9.* /run/mbl-clean10.* /run/mbl-image10.* /run/mbl-estage.* /marble-trial10 /usr/libexec/marble-policy-launch;do
 [ ! -e "$p" ] && [ ! -L "$p" ] ||exit 79
done
if grep -Eq '/run/(mbl-clean10|mbl-image10|mbl-estage|mbl-rpm9)[.]' /proc/self/mountinfo;then exit 76;fi
[ "$(lxc-info -n android -pH)" = 1445 ]
[ -f /run/marble-halium/mounted ] && [ ! -e /run/marble-halium/hardware-policy ] && [ ! -e /marble-trial9 ]
echo 'production_root=unchanged|temporary_mounts=0|candidate_installed=0'
"""
    subprocess.run(['sh','-n'],input=body.encode(),check=True)
    return body
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    items=get(d)
    if len(sys.argv)==2:print('packages',len(items[0]),'manifest',sha(items[1]['inputs.sha256']),'receiver',sha(items[2].encode()))
    elif sys.argv[2:] == ['--render-retirement']:print(clear(d),end='')
    else:
        need(sys.argv[2]=='--stage' and len(sys.argv)==4,'action')
        with use(receive,recipe=lambda _:items):
            sys.exit(receive.stream(d,'input1',Path(sys.argv[3])))
