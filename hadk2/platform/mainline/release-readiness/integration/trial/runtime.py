"""Cross-check trial identity, overlay, running libraries and Android progress.
No remote commands or boot actions. Passing is insufficient for OS acceptance.
"""
import argparse, runpy, uuid
from material import *

PLATFORM='/usr/lib64/libhybris-platformcommon.so.1.0.0'
WAYLAND='/usr/lib64/libhybris/eglplatform_wayland.so'
REL='7.2.8-marble-hadk2'
CANDIDATE='80bfb042a316740c3b5e15a90812a9991436d1951d4464fb64164b9642d619db'
PROGRESS=runpy.run_path(str(HERE.parent/'android-init/progress.py'))['evaluate']
EARLY=runpy.run_path(str(HERE.parent/'early-log/coverage.py'))['evaluate']
NAMES=('kernel-adaptation-halium-marble-hadk2','adaptation-marble-init-policy','adaptation-marble-native-aw88263s',
       'adaptation-marble-dsme-temperature','adaptation-marble-usb-modes','adaptation-marble-sensorfw-als',
       'droid-config-halium-marble','libhybris','libhybris-libEGL','libhybris-libGLESv2',
       'libhybris-libhardware','libhybris-libsync','libhybris-libwayland-egl')
LIBS=tuple('/usr/lib64/'+k for k in ('libhybris-platformcommon.so.1.0.0','libhybris-common.so.1.0.0',
    'libhybris-eglplatformcommon.so.1.0.0','libhybris-hwcomposerwindow.so.1.0.0','libEGL.so.1.0.0',
    'libGLESv2.so.2.0.0','libhardware.so.2.0.0','libsync.so.2.0.0','libhybris/eglplatform_hwcomposer.so',
    'libhybris/eglplatform_wayland.so'))

def rx(p,s):
    m=re.fullmatch(p,s)
    need(m is not None,'malformed record '+p)
    return m.groups()

def unique(pattern,s):
    values=re.findall('^'+pattern+'$',s,re.M)
    need(len(values)==1,'non-unique record '+pattern)
    return values[0]

def identity(s):
    need(str(uuid.UUID(s))==s and uuid.UUID(s).int!=0,'boot ID')
    return s

def tables(d):
    w=work(d)
    rows=checked(d/'clean-inputs/expected.tsv','97cd80b4f3472403289e933b8a5b0720f423d35c4f21c779928dd755d522012f').decode().splitlines()
    rpm={}
    for line in rows:
        name,arch,epoch,v,r,h=line.split('\t')
        if name in NAMES:
            need(epoch=='0' and name not in rpm,'package')
            rpm[name]=f'rpm={name}-{v}-{r}.{arch}|{h}'
    need(len(rpm)==len(NAMES),'RPM coverage')
    refs={k:h for h,k in (s.split() for s in checked(w/'init-runtime-20261219/joint1/mobile.sha256',BIND).decode().splitlines())}
    spec={}
    for role,where in [('new','pkg01/new'),('old','stock')]:
        hashes={}
        for k,h in refs.items():
            if not k.startswith('hybris/'+role+'/'):continue
            data=checked(w/'hybris-full-20261219'/where/Path(k).name,h)
            f=io.BytesIO(data);f.seek(96);table(f);f.seek(-f.tell()%8,1);tags,header=table(f)
            if role=='new':need(rpm[tags(1000)[0]].endswith('|'+header),'package header')
            for p,m,t,digest,flags in files(tags):
                if p in LIBS:
                    need(p not in hashes and stat.S_ISREG(m) and len(digest)==64,p)
                    hashes[p]=digest
        need(set(hashes)==set(LIBS),'hybris contents')
        spec[role]=hashes
    need([k for k in LIBS if spec['new'][k]!=spec['old'][k]]==[PLATFORM],'distinctive library')
    views=checked(w/'init-runtime-20261219/pack1/policy/candidate.sha256',CANDIDATE).decode().splitlines()
    mounts={k:h for h,k in (line.split() for line in views)}
    need(len(views)==len(mounts)==41,'mount list')
    return [rpm[k] for k in NAMES],spec,mounts

def graphics(txt,boot,spec,release):
    lines=txt.splitlines()
    need(len(lines)==len(LIBS)+3 and lines[-1]=='end='+boot,'renderer boundaries')
    pid,tick=rx('boot='+re.escape(boot)+r'\|pid=([1-9]\d*)\|start=([1-9]\d*)\|kernel='+re.escape(release),lines[0])
    need(lines[1]=='adreno=1|alternate=0','renderer selection')
    mapped=set()
    digests={}
    for line in lines[2:-1]:
        p,n,h=rx(r'library=([^|]+)\|mapped=([01])\|digest=([0-9a-f]{64})',line)
        need(p in LIBS and p not in digests,'library identity')
        digests[p]=h
        if n=='1':mapped.add(p)
    need(set(LIBS)-{WAYLAND}<=mapped,'unmapped dependencies')
    profiles=[k for k,x in spec.items() if x==digests]
    need(len(profiles)==1,'unrecognized payload')
    return dict(pid=int(pid),ticks=int(tick),mapped=len(mapped),role=profiles[0],platformcommon=digests[PLATFORM])

def rules(d):
    return {IDENTITY:'fe6299a497000a47fd1e5fcf92cf87f9b621be690d5272f1e6214ceb764da7de',
        '/run/marble-trial/selected':sha(b'trial=9|storage=overlay|confirmation=held|profile=hardware_policy\n'),
        '/etc/fstab':'76b249e507ad9793bfabc7f110b40bd7a9761c81f1af86f7d6e31f79959ca3f4',
        HOLD:'51dd6220a80d5a2968169d583e533a6b2bc60cc65d8bb416eaf1213629857179'}

def parse(t,previous,rpms,mounts,required):
    lines=iter(t.splitlines())
    def take():return next(lines,'')
    boot,=rx(r'boot=([0-9a-f-]+)\|board=marble\|os=5\.3\.0\.26\|kernel=7\.2\.8-marble-hadk2',take())
    need(identity(boot)!=identity(previous) and boot!=OBSERVED,'unchanged or old boot')
    need(take()=='args=1bb4524c9cefc27cf016fc46a020d76a64bb642d6ec0ef5cf771278e0c3b94ed|dt=8d4edc20c0a78cab851220cb146df0e1cb182abe03f7a7065ecabc2ab4948f0e','paired arguments')
    need(take()=='root=overlay|home_mounts=0' and take()=='protect=3|direct_mounts=0','storage isolation')
    for path,digest in required.items():need(take()==digest+'  '+path,'profile '+path)
    need(take()=='slot=inactive|condition=false|invoked=0','confirmation hold')
    host,hstart,android,astart=rx(r'host=([1-9]\d*)\|ticks=([1-9]\d*)\|android=([1-9]\d*)\|ticks=([1-9]\d*)',take())
    need(1<int(host)!=int(android) and 1<int(android) and int(hstart)<=int(astart),'init ownership')
    need([take() for _ in rpms]==rpms,'package mismatch')
    visible={}
    for path,h in mounts.items():
        inode,=rx('view='+re.escape(path)+r'\|ro=1\|inode=([1-9]\d*:[1-9]\d*)\|hash='+h,take())
        need(inode not in visible.values(),'inode reuse')
        visible[path]=inode
    moment,=rx(r'time=(\d+\.\d+)',take())
    need(take()=='end='+boot and not list(lines),'witness length or boot')
    return (boot,host,hstart,android,astart,visible),float(moment)

def evaluate(d,records,previous):
    rpms,spec,mounts=tables(d)
    required=rules(d)
    before,start=parse(records['before'],previous,rpms,mounts,required)
    after,stop=parse(records['after'],previous,rpms,mounts,required)
    need(before==after and 12<=stop-start<120,'lifetime')
    boot,host,_,android,tick,_=before
    app=graphics(records['renderer'],boot,spec,REL)
    need(app['role']=='new','stock renderer')
    progress=records['progress']
    service=PROGRESS(progress,boot,host)
    windows=[float(v) for v in re.findall(r'^window=\d+\|uptime=(\d+\.\d+)\|',progress,re.M)]
    need(start<=windows[0]<windows[-1]<=stop and int(android)==service['init_pid'] and int(tick)==service['init_start_ticks'],'Android identity')
    early=records['early']
    need(early.startswith('boot='+boot+'|'),'early window mismatch')
    head=EARLY(early,previous)
    # Distinguish a missing lazy service from an affirmative observation.
    # This gate intentionally does not trigger a Health query.
    status=re.findall(r'^unit=health-hal-2-1\|state=(\w*)\|pid=(\d*)$',progress,re.M)
    provider=bool(len(status)==4 and len(set(status))==1 and status[0][0]=='running' and
                  status[0][1].isdigit() and int(status[0][1])>1)
    return dict(boot=boot,host=int(host),container=int(android),renderer=app,mounts=len(mounts),
                policy_loaded=True,android_ready=service['ready'],remaining=service['pending'],
                health_observed=provider,health_api_tested=False,early_ready=head['ready'],
                trial_checks_passed=provider and service['ready'] and head['ready'],
                physical_recovery_verified=False,release_approved=False)
if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('artifact',type=Path)
    parser.add_argument('records',type=Path)
    parser.add_argument('--previous',required=True)
    a=parser.parse_args()
    try:
        records={}
        for k in ('before','after','progress','renderer','early'):
            p=a.records/(k+'.log')
            need(p.is_file() and not p.is_symlink() and p.stat().st_size<32000,k)
            records[k]=p.read_text()
        result=evaluate(a.artifact.absolute(),records,a.previous)
    except (ValueError,OSError,KeyError) as e:
        print('trial_identity=unverified|reason='+str(e),file=sys.stderr)
        sys.exit(2)
    print(json.dumps(result,indent=2,sort_keys=True))
    sys.exit(0 if result['trial_checks_passed'] else 1)
