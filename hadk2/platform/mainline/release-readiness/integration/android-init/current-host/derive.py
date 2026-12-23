"""Derive a current-kernel candidate from the exact, already observed 12D RPM."""
import os,sys,json,hashlib,re,subprocess,base64,io,runpy,tarfile,fcntl
from pathlib import Path
here=Path(__file__).resolve().parent
BOOT='856f0da2-94d5-4992-8d0c-3f636c97665c'
PRE='361a4524-f25c-4ebe-bd66-08807873c80c'
SHA='51c18c110f40daac9547db81ef43fc8aea68b3c06e056da5e05e0703800b4345'
NEVRA='adaptation-marble-init-policy-0.1-1.current1.aarch64'
NEXT=NEVRA.replace('current1','current1.kgsl1')
PRIOR='3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e'
HEADERS='5ceea285f0c7252b926b23e108dc5d96aae40628fdc78c6eec55bf91329a1fe9'
PROFILE={502:('90b93493f03c9456ae2cf889304f5466fd599e1ef849d90d65dfa1545f258e25',
              '40023bfd654129637393d55db4e9e5855deb1fc232e761162fecc96e62d428d9'),
         503:('518a1a2999a953bbf8cdbc87024f65a479f90888cc6b6e2a2a9eab124591e2cd',
              'a43d3ce944f28556eb4448f3b7d5cd8113f09175920c3ba356ca556f8b54ced3')}
def need(ok,k):
    if not ok:raise ValueError(str(k))
def sha(b):return hashlib.sha256(b).hexdigest()
def pinned(p,h):
    need(p.is_file() and not p.is_symlink() and p.stat().st_size<5000000,p)
    b=p.read_bytes()
    need(sha(b)==h,p.name)
    return b
def edit(b,a,c,count=1):
    need(b.count(a)==count,a)
    return b.replace(a,c)
def hashes(files):
    return ''.join(sha(v)+'  '+k+'\n' for k,v in sorted(files.items())).encode()
def base(d):
    return d.parent/'wave12d-init-policy'
def previous(d):
    return pinned(base(d)/(NEVRA+'.rpm'),SHA)
def bindings(d):
    path=d/'phone-binding.json'
    need(path.resolve()==path and path.stat().st_uid==os.getuid() and not path.stat().st_mode&0o077,'binding')
    now=json.loads(path.read_bytes())
    prior=json.loads((d.parent/'boot-recheck-20261220/phone-binding.json').read_bytes())
    need(now==dict(prior,boot_id=BOOT) and now['peer']=='192.168.3.103' and prior['boot_id']==PRE,'transport')
    return ['ssh','-T','-i',now['key'],'-o','IdentitiesOnly=yes','-o','BatchMode=yes','-o','StrictHostKeyChecking=yes','-o',
            'UserKnownHostsFile='+now['known_hosts'],'-o','ConnectTimeout=6','-o','ServerAliveInterval=6','-o','ServerAliveCountMax=2','root@'+now['peer']]
def load_rpm(path):
    order=subprocess.check_output(['bsdtar','-tf',path],timeout=6).decode().splitlines()
    need(len(order)==len(set(order)) and len(order)<85,'manifest')
    result={}
    for k in order:
        if k.endswith('/'):continue
        if k.startswith('./usr/share/marble-init-policy/'):entry='policy/'+k.split('/',4)[-1]
        elif k.startswith('./usr/libexec/marble-policy-launch/'):entry='launch/'+k.split('/',4)[-1]
        elif k=='./usr/lib/systemd/system/droid-hal-init.service.d/zzz-marble-hardware-policy.conf':entry=Path(k).name
        elif k in ('./usr/share/marble-init-policy','./usr/libexec/marble-policy-launch'):continue
        else:raise ValueError('unexpected path '+k)
        if entry=='policy/edits' or entry.startswith('policy/edits/') and not entry.endswith('.lines'):continue
        need(re.fullmatch('[a-zA-Z0-9._@/-]+',entry) and '..' not in entry and entry not in result,entry)
        result[entry]=subprocess.check_output(['bsdtar','-xOf',path,k],timeout=5)
    return result
def validate(d):
    previous(d)
    old=load_rpm(base(d)/(NEVRA+'.rpm'))
    need(sha(old['launch/prepare.sh'])=='c11e720c7a2bc400b2ac627e873a43025eb36f0ef049927f468b74b3b2dd862e','script')
    need(old['policy/SHA256SUMS']==hashes({k[7:]:v for k,v in old.items() if k.startswith('policy/') and k!='policy/SHA256SUMS'}),'policy')
    for name,b in old.items():need(b==(base(d)/'build/source'/name).read_bytes(),name)
    return old

def proof(d):
    # Compare the current host with the historical template at the byte level.
    root=d.parent/'current-host-20261220'
    cap=(root/'before.log').read_text()
    board=pinned(root/'static/android.conf',PROFILE[503][0])
    legacy=pinned(d.parent/'board-packages-20261219/android.conf',PROFILE[502][0])
    replace=lambda s:edit(s,b'allow = c 503:0 rw\n',b'allow = c 502:0 rw\n',2)
    need(replace(board)==legacy,'only two KGSL permissions')
    env=pinned(root/'live/android.conf','c5276d538d1bd8143f6921de578413085d499c73119f34d1d3d0802c7b3c8935')
    api=runpy.run_path(str(here.parent/'plan.py'))
    old=api['old'](d.parent/'android-init-20261219')[1][api['CONF']]
    need(env.startswith(board) and replace(env)==old and old.startswith(legacy),'ordinary LXC')
    profiles={502:old,503:env}
    for major,raw in profiles.items():
        for number,node in enumerate(['binder','hwbinder','vndbinder'],1):
            raw=edit(raw,('c 505:%s rwm'%number).encode(),('c '+node+' rwm').encode(),2)
        need(sha(raw)==PROFILE[major][1],'Binder-normalized LXC profile')
    for path,expect in [(root/'nodes.log',PRE),(d/'nodes.log',BOOT)]:
        rows=path.read_text().splitlines()
        need(rows[0].startswith('boot='+expect+'|kernel=7.2.8') and rows[-1].startswith('end='+expect+'|pid='),'board identity')
        need({'sys=/sys/class/kgsl/kgsl-3d0/dev|503:0','node=/dev/kgsl-3d0|503:0',
              'node=/run/marble-hwc2-prepare/dev/kgsl-3d0|503:0','guest=kgsl-3d0|503:0',
              'owner=/sys/devices/platform/soc@0/3d00000.gpu',PROFILE[503][0]+'  /usr/share/marble-halium/android.conf',
              sha(env)+'  /run/marble-halium/android.conf'}<=set(rows),'KGSL number')
        need(any(re.fullmatch(r'binding=tmpfs\|hwc=(\d+:\d+)\|profile=\1',x) for x in rows),'missing prepared bind')
    ref=d.parent/'empty-image-20261219/stock/usr/libexec'
    prep='prepare-sidecar-hwc2-lxc.sh'
    orig=pinned(ref/'marble-official/marble-halium-hwc2'/prep,'23de31af51fbcde549e067819afb292ad8c991b71e566fc4a763101c9812372e')
    native=pinned(root/'static'/prep,'479def43865ac1788404c7f76720f4644182c6f5dc86b70b9a7067845e8b58eb')
    patch=lambda b:edit(b,b'7.2.8-marble-hadk2',b'7.2.8')
    need(patch(orig)==native,'prepare revision')
    wrapper=pinned(ref/'marble-startup/prepare-graphics.sh','0b1fb3e1cb0db2694bdf13facd16217f1922bd10a107303c234e3d9738c7df10')
    require=edit(patch(wrapper),sha(orig).encode(),sha(native).encode())
    need(require==pinned(root/'static/prepare-graphics.sh','a7f9b82adf886193dd7ffc369db779b4503889d19991390417772eb7140fc7fa'),'wrapper')
    got={Path(name).name if not name.startswith('/run/') else 'live':base64.b64decode(''.join(text.split()),validate=True)
         for name,text in re.findall(r'^payload=(.+)\n((?:[A-Za-z0-9+/=]+\n)+)end_payload$',cap,re.M)}
    need(got=={'live':env,'android.conf':board,prep:native,'prepare-graphics.sh':require},'phone payloads')
    return profiles

def candidate(d):
    old=validate(d)
    proof(d)
    new=old.copy()
    board=new.pop('policy/board.sha256')
    digest=new.pop('policy/base.digest')
    need(sha(board)=='f7ca8a6aeee661153366b310f4e76ba49bbefc6aabeb8f8184f2f0b41a490215' and digest.decode().strip()==PROFILE[503][1],'fixed profile')
    for major,(pin,normalized) in PROFILE.items():
        new['policy/board.%d.sha256'%major]=edit(board,PROFILE[503][0].encode(),pin.encode())
        new['policy/base.%d.digest'%major]=(normalized+'\n').encode()
    key='policy/stage.sh'
    new[key]=edit(new[key],b'sha256sum -s -c "$data/board.sha256" || fail board',b'''plain /run/kgsl.major ||fail kgsl
major=$(cat /run/kgsl.major) ||fail kgsl
case "$major" in 502|503) ;; *) fail kgsl;;esac
sha256sum -s -c "$data/board.$major.sha256" || fail board''')
    new[key]=edit(new[key],b'$data/base.digest',b'$data/base.$major.digest')
    key='policy/SHA256SUMS'
    new[key]=hashes({k[7:]:v for k,v in new.items() if k.startswith('policy/') and k!=key})
    key='launch/prepare.sh'
    v=edit(new[key],sha(old['policy/SHA256SUMS']).encode(),sha(new['policy/SHA256SUMS']).encode())
    v=edit(v,b'"$pkg/board.sha256"',b'"$board_list"',2)
    token=b'\n(\n    cd "${prefix:-/}"'
    v=edit(v,token,b'\n'+(here/'kgsl.inc').read_bytes()+token)
    v=edit(v,b'empty "$output" ||fail occupied\n# Both paths',b'''empty "$output" ||fail occupied
[ "$(kgsl_profile)" = "$major" ] ||fail kgsl-changed
# Both paths''')
    new[key]=v
    new['launch/launcher.sha256']=hashes({k:new['launch/'+k] for k in ('prepare.sh','selected.sh')})
    new['launch/select.sh']=edit(old['launch/select.sh'],sha(old['launch/launcher.sha256']).encode(),sha(new['launch/launcher.sha256']).encode())
    spec=pinned(base(d)/'build/source/launch.spec','697c5928e6772024396b8dc13f9b7b9e352f6379d5fb6d42cfddc64a95c39f02')
    new['launch.spec']=edit(spec,b'Release: 1.current1\n',b'Release: 1.current1.kgsl1\n')
    for key,b in new.items():
        if key.endswith('.sh'):subprocess.run(['sh','-n'],input=b,timeout=4,check=True)
    return new
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    result=candidate(d)
    print(hashes(result).decode(),end='')
