#!/usr/bin/env python3
"""Offline derivation only, keeping the original capture intact."""
import os,json,sys,re,tarfile,io,subprocess
from pathlib import Path
from candidate import derive,verify_graph,BASE,POST,INIT,HEALTH,MANAGERS,DEDICATED,START,IPA,VENDOR,SYSTEM,BLOCKED
from rules import need,sha,here,BOOT,sections
from plan import CONF,CODEC
ROLES='68e33fe04716f62e80244d94728d62e9f395d303ac0368581defd06088c441f0'
def make(d):
    orig,patches,configs=derive(d)
    proof=verify_graph(d,orig,patches)
    role=(d/'init-roles-20261219-085737.log').read_bytes()
    need(sha(role)==ROLES,'role metadata')
    facts={k:v for k,v in re.findall(r'^mode=([^\n|]+)\|(.*)$',role.decode(),re.M)}
    need(len(facts)==217 and facts.keys()==orig.keys(),'matching inputs')
    for n in ('32','64'):need('missing=/system/bin/app_process'+n in role.decode().splitlines(),'zygote changed')
    for k in ('/vendor/bin/install-recovery.sh','/dev/block/by-name/misc','/dev/kmsg','/dev/ipa'):
        need('missing='+k in role.decode().splitlines(),k)
    need('present=/vendor/bin/poweroffm64' in role.decode().splitlines(),'charger hook')
    targets=[r.split()[3] for v in configs.values() for r in v.decode().splitlines() if r.startswith('lxc.mount.entry')]
    docs={}
    need(len(patches)==37 and not set(targets)&patches.keys(),'LXC collision')
    for file,b in patches.items():
        need(re.fullmatch(r'(system/etc/init/(hw/)?|vendor/etc/init/)[a-zA-Z0-9._@-]+[.]rc',file) or file==POST,file)
        need('..' not in file and not file.startswith('/') and orig[file]!=b and b,file)
        attrs=facts[file].rsplit(':',1)
        need(int(attrs[1])==len(orig[file]),file)
        need(attrs[0]==('0:2000:755' if file==POST else '0:0:644'),file)
        docs[file]=dict(source=sha(orig[file]),candidate=sha(b),attributes=attrs[0])
    m=sorted(patches)
    cfg=''.join(f'lxc.mount.entry = {BASE}/{k} {k} none bind,ro 0 0\n' for k in m)
    if any(x in cfg for x in ['dev/','sys/','proc/',' writable','create=',' cgroup','..']):raise ValueError('non-policy mount')
    result={k:patches[k] for k in m}
    result['source.sha256']=''.join(sha(orig[k])+'  '+k+'\n' for k in m).encode()
    result['candidate.sha256']=''.join(sha(patches[k])+'  '+k+'\n' for k in m).encode()
    result['scope.conf']=cfg.encode()
    # Input drift in other active fragments can re-introduce an interface
    # provider, so require the complete snapshot for any integration.
    result['inventory.sha256']=''.join(sha(orig[k])+'  '+k+'\n' for k in sorted(orig)).encode()
    proof.update(boot=BOOT,targets=docs,read_only_bindings=len(m),health_template=sha(patches[HEALTH]),
                 launch_approved=False,android_boot_proven=False,source_manifest=sha(result['inventory.sha256']))
    return result,proof
def build(d):
    out,report=make(d)
    sub=d/'candidate'
    for k,data in out.items():need((sub/k).read_bytes()==data,k)
    need(json.loads((sub/'plan.json').read_text())==report,'activation plan')
    items=out|{'test.sh':(here/'mounts.sh').read_bytes()}
    items['SHA256SUMS']=''.join(sha(v)+'  '+k+'\n' for k,v in sorted(items.items())).encode()
    b=io.BytesIO()
    with tarfile.open(fileobj=b,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for k,v in sorted(items.items()):
            obj=tarfile.TarInfo(k);obj.size=len(v);obj.mode=0o600;t.addfile(obj,io.BytesIO(v))
    packed=b.getvalue()
    need(len(packed)<175000,'test packet budget')
    base=(here/'mount-wrapper.sh').read_text()
    need(base.count('ARCHIVE_SHA')==1,'missing pin')
    wrapper=base.replace('ARCHIVE_SHA',sha(packed))
    for s in [items['test.sh'],wrapper.encode(),items[POST]]:
        subprocess.run(['sh','-n'],input=s,timeout=3,check=True)
    return packed,wrapper
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve();mode=sys.argv[2]
    need(d.name=='init-handoff-20261219' and os.getuid()!=0,'workspace snapshot')
    if mode=='--prepare':
        files,report=make(d)
        folder=d/'candidate';folder.mkdir()
        for name,data in files.items():
            p=folder/name;p.parent.mkdir(exist_ok=True,parents=True)
            with p.open('xb') as f:f.write(data)
        (folder/'plan.json').write_text(json.dumps(report,indent=2,sort_keys=True)+'\n')
        print('offline=prepared|files=%d|android_booted=0'%len(report['targets']))
    else:
        need(re.fullmatch('policy[0-9]+',mode),mode)
        payload,wrapper=build(d)
        for n,b in [('tar',payload),('sh',wrapper.encode())]:
            with (d/(mode+'.'+n)).open('xb') as fd:fd.write(b)
        print(mode,sha(payload),len(payload))
