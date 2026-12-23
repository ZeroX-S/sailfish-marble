#!/usr/bin/env python3
"""Recheck real Lipstick metadata, local FBOs and independent private v3 swaps."""
from private import *
from collections import Counter
sys.path.insert(0,str(BASE))
from measure import metrics,check_pixels,once
RUNS=[
 ('small','545885399c6810eb954134fce7da223766fc910cbed2b3e5b80a9d239179169c'),
 ('live-pair','da83a88f0492a40f2e838d6038ef6008dececf1abffe7287b338b1ddcad88c8a'),
 ('private-v3','76d6e41d77dd17a1b9fa7db6735a03eff432e836ead1fc427d1264e325f6ab0a'),
 ('live-pair','9df0c9a151c93363b6c2fb4340654ec219c92c749e8b593da4ec646ecd270663'),
 ('private-v3','1aeb5437866ea5c3c0766ea5ae80ee1f26ae22eb627a1e05ff2c6291ce5656f5')]
CHIP='egl=1.5|platform=wayland|vendor=mesa|renderer=zink-turnip-725|surface=none'
MAP='private_maps=31|mixed_vendor=0'
def exact(text,*rows):
    data=text.splitlines()
    for line in rows:check(data.count(line)==1,line)
def rate(out):
    size,secs=once((out/'transfer.log').read_text(),r'^archive_bytes=(\d+)\|seconds=([\d.]+)\|rate_limit=1048576$')
    check(0<int(size)<60000000 and 0<float(secs)<108 and int(size)/float(secs)<=1048576,out)
def compiled(out,exe,exe_pin,log_pin,manifest_pin,kind):
    text=read(out/'build.log',log_pin)
    exact(text,'boot='+BOOT,'end='+BOOT,'production_pid=7872','final_pid=7872','inputs.sha256: OK','input_archive=verified',
          '13.5.0','returned='+exe,exe_pin+'  '+exe,'private_build_cleaned=yes|rc=0','exit=0',
          f'build={kind}|units=1|jobs=1|cpu=0|caps=0|gpu=absent|wayland=absent')
    binary=out/exe
    check(digest(binary)==exe_pin and 'warning:' not in text and 'error:' not in text and 'AArch64' in text,'binary')
    check(int(once(text,r'^admission=idle\|cpu=0\|nice=19\|bat_deci_c=(\d+)$'))<350,'admission')
    check(all(int(once(text,'^'+k+r'_temp=(\d+)$'))<355 for k in ('before','after')),'thermal')
    saved=read(out/'inputs.sha256',manifest_pin)
    pins={line[66:]:line[:64] for line in saved.splitlines()}
    check(pins['tools/'+WL]==WL_SHA and len(pins)==len(saved.splitlines()),'Wayland headers')
    for k in ('compile.sh','inside.sh'):check(digest(out/k)==pins[k],k)
    for name,pin in HEADERS.items():check(pins['source/include/'+name]==pin,name)
    for k,pin in pins.items():
        if k.endswith('.c'):check(digest(out/Path(k).name)==pin,k)
    check(manifest_pin+"  inputs.sha256" in (out/'invoke.sh').read_text(),'verified manifest')
    rate(out)
    return pins
def before_after(d):
    inv=read(d/'client-facts-20261219-104533.log','d6dfa51b2c5ef51066330f5803d45e7ad6b985126e5d37d0d3565f56b51d5f1d')
    end=read(d/'client-verified-20261219-111309.log','bdfbcffead467443745b0a6c299982375cf04a61145667e229acdfc5643a72b3')
    exact(inv,'boot='+BOOT+'|os=5.3.0.26|kernel=7.2.8|arch=aarch64','meta=/run/display/wayland-0|socket|100000:995:766',
          'renderer=/android/vendor/lib64/egl/libEGL_adreno.so','renderer=/usr/lib64/qt5/plugins/platforms/libhwcomposer.so',
          'renderer=/usr/lib64/libhybris-platformcommon.so.1.0.0','absent=/dev/dri/renderD128','system_failed=0',
          'meta=/dev/kgsl-3d0|character special file|100000:0:600','absent=/usr/libexec/marble-turnip')
    before=re.findall(r'^process=.*$',inv,re.M)
    check(len(before)==len(set(before))==5 and 'process=lipstick|pid=14607|start=4401|uid=100000' in before,'live compositor')
    prior=read(d/'client-after-20261219-105809.log','062556315a1e7f85ac5d13de013e80b32eb37a007d79348beba7d39d57a23ab5')
    for s in (prior,end):
        exact(s,'cleanup=confirmed|temporary_files=0|instances=0','display_socket=unchanged','vendor=1|private=0',
            'gpu=suspended','failed=0','end='+BOOT,'package adaptation-marble-private-turnip is not installed',
            'package=libhybris-0.0.5.58-1.14.1.bso.aarch64|bcf27c845e7e7a21be89faf67ea1293f7fb66f4d',
            'package=wayland-1.26.0+git1-1.10.2.jolla.aarch64|7d1a477cee7acdad75a114878dc38eb95b7b11d8')
        check(re.findall(r'^process=.*$',s,re.M)==before,'process restart')
        check(len(once(s,r'^faults=([0 ]+)$').split())==8 and int(once(s,r'^screen=4\|battery=(\d+)$'))<350,'post health')
        check(float(once(s,r'^journal=\d+\|first=8\.350173\|last=([\d.]+)\|ahb=282\|last_ahb=37862\.194147$'))>52783,'time')
    check(len(set(re.findall(r'^([a-z0-9.-]+\.ko): OK$',end,re.M)))==6,'modules')
    exact(end,'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    return dict(active_desktop='Lipstick with stock Adreno and libhybris',processes_unchanged=5,
        retained_ahb=282,new_logged_ahb=0,private_package_on_live_root=False,audio=11,system_failed=0)
def trace(s,mode,phases):
    check('AHBERROR' not in s and not re.search('client_error=|init_error=|[Ww]arning|[Aa]borted|[Ss]egmentation|[Pp]rotocol error',s),'errors')
    exact(s,'boundary=cpu0|nice=19|wayland_peer=14607|socket=27:5340',
          'private_package=verified|nevra='+RPM[:-4]+'|paths=18|production=unchanged',
          'rollback_package=pass|headers=795|production=unchanged','cleanup=0|instance_present=no|bl_power=4',
          'phone_probe_exit=0|case='+mode,'trace_loss=0','trace_done=1|boot='+BOOT)
    m=metrics(s)
    check(m['boot']==BOOT and list(m['phases'])==['pkg-'+x for x in phases],'phase order')
    for name,stats in m['phases'].items():
        check(stats['ahb']==0 and not any(int(x) for x in once(s,'^'+name+r'\|faults=([0-9 ]+)\|pages=[0 ]+$').split()),'faults')
        check(once(s,'^checkpoint='+name+r'\|.*?\|state=([^|]*)\|')=='suspended','GPU idle')
        if name=='pkg-registry':check(not any(stats.values()),'registry used the GPU')
        else:check(stats['submitted']>0 and stats['created']==2 and stats['powerups'] and stats['irq'],'GPU activity')
    return m
def direct(s,mode):
    pid=once(s,r'^peer=14607\|uid=100000\|self_uid=100000\|self_pid=([1-9]\d*)$')
    exact(s,REG,GEOMETRY)
    if mode=='registry':
        expected=[(8,8,1),(8,8,0)]
        check(not re.search('^(fbo|egl)=',s,re.M),'nonrender control')
    else:
        exact(s,CHIP,MAP)
        expected=[(128,80,1)]
        if mode=='full':expected.extend([(257,385,0),(1080,2400,1),(1080,2400,0)])
        check(re.findall(r'^fbo=.*$',s,re.M)==
              [f'fbo={i}|pixels={w*h}|mismatch=0|premultiplied={1-f}' for i,(w,h,f) in enumerate(expected)],'FBO')
    check(re.findall(r'^unattached=.*$',s,re.M)==
         [f'unattached={i+1}|size={w}x{h}|format={f}|stride={w*4}|bytes={w*h*4}|sync=2' for i,(w,h,f) in enumerate(expected)],'shm sync')
    n=len(expected)
    exact(s,f'client=done|mode={mode}|buffers={n}|roundtrips={3+2*n+(mode!="registry")}|surfaces=0|commits=0')
    return dict(pid=int(pid),buffers=n,fbo_pixels=sum(w*h for w,h,f in expected) if mode!='registry' else 0)
def protocol(s,kind):
    qt=kind!='v3egl'
    name=kind[2:]
    exact(s,f'private_protocol={name}|offered=3|bound=3|surfaces={2 if qt else 1}|damage=8|damage_buffer=0|refresh_mhz=120000|host_socket=absent')
    if qt:
        exact(s,'qt_renderer=zink Vulkan 1.4(Turnip Adreno (TM) 725 (MESA_TURNIP))|version=5.6.3|qpa=wayland')
        wanted=1 if name=='opaque' else 0
        check(re.findall(r'^commit=.*\|format=(\d+)\|mismatched=0$',s,re.M)==[str(wanted)]*8,'shm format')
        if name=='alpha':
            exact(s,'qt_alpha_sequence=pass|states=8')
            s=s.replace('qt_alpha_sequence=pass','qt_sequence=pass')
    else:exact(s,'client=finished|frames=8')
    return check_pixels(s,'qt' if qt else 'egl')
def analyze(text,mode):
    phases={'small':['registry','small'],'live-pair':['registry','small','full'],'private-v3':['v3egl','v3opaque','v3alpha']}[mode]
    values=trace(text,mode,phases)
    runs=[];pixels=0;current=text;use_private=mode=='private-v3'
    for phase in phases:
        token='test=pkg-'+phase+'|rc=0\n'
        check(current.count(token)==1,'phase status')
        part,current=current.split(token)
        if use_private:pixels+=protocol(part,phase)
        else:runs.append(direct(part,phase))
    values.update(clients=runs,private_pixels=pixels)
    return values
def audit(d):
    post=before_after(d)
    compiled(d/'build1','client',CLIENT,'b9a1d31351776c72a0d8a682a27085b7e14c0e3d7c5c9bf8bd16015ac29d5a49',
             'f4dca1aec566dd7dbd6c5d22e7971cf93eb2e2dbdde79225f14387e87f9ecb94','client')
    compiled(d/'v3-1','v3server',SERVER,'0b4058a5357f98159aeda75d6fa085392e9c226861b8d303a640cfa8a897dd86',
             '4917802fa237495f959502912e97b60678edeb4d8594554e831f84b53cf5b87f','server-v3')
    check((d/'build1/wayland.c').read_bytes()==(here/'wayland.c').read_bytes(),'client source')
    _,source,compile_cmd=params(d)
    check((d/'v3-1/private.c').read_bytes()==source and (d/'v3-1/compile.sh').read_text()==compile_cmd,'v3 source')
    ctrl=read(d/'wl-ctrl1-20261219-104956.log',CONTROL)
    check(ctrl.count('bl_power=4|gpu=suspended|socket=27:5340')==2 and 'clean=0' in ctrl.splitlines(),'control')
    first=direct(ctrl,'registry')
    reports=[];negative=0
    for idx,(mode,pin) in enumerate(RUNS,1):
        folder=d/f'trial{idx}';rate(folder)
        cmd,parts=recipe(d,mode,extra(d) if mode=='private-v3' else None)
        check((folder/'suite.sh').read_text()==cmd and (folder/'SHA256SUMS').read_bytes()==manifest(parts),'exact trial')
        text=read(folder/'suite.log',pin)
        reports.append(analyze(text,mode))
        tests=['boundary=cpu0','trace_loss=0','cleanup=0','headers=795','production=unchanged','phone_probe_exit=0',
               'adreno_cmdbatch_retired','kgsl_issueibcmds','status=CACHE_CLEAN_TS','trace_done=1','bl_power=4']
        tests+=['surfaces=0','peer=14607','self_uid=100000','buffers=2',MAP,CHIP,'mismatch=0','compositor=3','mask=3'] if mode!='private-v3' else [
            'qt_alpha_sequence=pass','host_socket=absent','bound=3','damage=8','qt_swapped=6','callbacks=8','mismatched=0','releases=8']
        for word in tests:
            check(word in text,word)
            bad=text.replace(word,'status=AHBERROR' if word=='status=CACHE_CLEAN_TS' else 'MISSING',1)
            try:analyze(bad,mode)
            except (ValueError,KeyError):negative+=1
            else:raise ValueError('missing evidence accepted '+word)
    check(len(set(r['run'] for r in reports))==5,'distinct trials')
    clients=[first]+[c for r in reports for c in r['clients']]
    check(len({x['pid'] for x in clients})==len(clients),'distinct clients')
    totals=Counter()
    for r in reports:
        for stats in r['phases'].values():totals.update(stats)
    return dict(boot=BOOT,post=post,first_control=first,results=reports,rpm_sha256=RPMSHA,
       compositor_version=3,reported_refresh_mhz=120000,physical_refresh_verified=False,actual_wayland_connections=len(clients),
       real_unattached_buffers=sum(x['buffers'] for x in clients),actual_surface_commits=0,live_fbo_pixels=sum(x['fbo_pixels'] for x in clients),
       private_v3_pixels=sum(row['private_pixels'] for row in reports),private_v3_frames=48,private_v3_alpha_frames=16,
       submitted=totals['submitted'],interrupts=totals['irq'],ahb=totals['ahb'],negative_cases=negative,
       shell_replaced=False,visible_output_tested=False,release_accepted=False)
if __name__=='__main__':print(json.dumps(audit(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
