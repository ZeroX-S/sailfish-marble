#!/usr/bin/env python3
"""Verify the measured discovery gap, IPHB poll recovery and the packaged update."""
from trial import *
from pack import CURRENT,NEW,IPHB,BASE,NAME,VERSIONS,data,helpers
from paired import CURRENT_RPM,NEXT_RPM
from current import assemble_current
import runpy,json,tempfile
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
RECORDS=[
 ('quick','89010fff08f2416463cd9614770015f4fdd9e1013afc05ab0879d3316bec63ce'),
 ('expiry','827c518f07f0f0f9306a72c68fe3ee881fc14deb493aea4036377e38aa3bf6b4'),
 ('fixed','f584c07959307066196d049aad7f76f92487c25f9f9c7d9e97434b9ddedf87fb'),
 ('post','0241f32942fe2434c47b9a107cb9fa104b8e73ff7e4994d6cb1c2b02080f73d5'),
 ('repair','647b3ba8dfa1c95d6b290c39079710f01167b51d54c230dd5fed05f9a25042cf')]
BUILDS=['dd1e4dea2ad878cfae38fb4941dff19f3f9c6ced971f0e4167e21cedb3e5e78a',
        '0d52d9dc7e1445c09eaef1c393932d0e88b78ee73d49eb4189b8f6679099d02f']
PACKS=['0c69335fea2e347f595db65ff6f479f7927a0d6f62f9fa2bed377c08880d251c',
       'aefb745d6143ed2fa3159ff540097c27bafff7fea2b547675bb16bb151dc7009']
PRE='7d606af851b3f3969070302aa5dcfdbd2cd56c15d10e9f96c11620220acb0430'
NEWR='69853de64eb4718c820424c11c37cc44e3dbd58d'
ABIR='5040bcc38bedcb43051a0578e2409c936abe5562'
PRIOR='10e017bcaa57913de104a7eafcd8c84771331eb8'
def exact(txt,*rows):
    lines=txt.splitlines()
    for r in rows:need(lines.count(r)==1,r)
def one(txt,regex):
    matches=re.findall(regex,txt,re.M)
    need(len(matches)==1,regex)
    return matches[0]
def rate(p):
    n,t=one((p/'transfer.log').read_text(),r'^archive_bytes=(\d+)\|seconds=(\d+\.\d+)\|rate_limit=1048576$')
    need(float(t)>0 and 0<int(n)/float(t)<=1048576,'rate')
    return float(t)
def build_proof(d):
    buildscript=runpy.run_path(str(here/'build-watch.py'))
    sources=buildscript['sources'](d)
    need({k:sha(v) for k,v in sources.items()}==json.loads((d/'inputs.json').read_text()),'recreate inputs')
    before=here.parents[2]/'thermal/marble-thermal.c'
    with tempfile.TemporaryDirectory(prefix='dsme-check-') as td:
        p=Path(td)/'thermal/marble-thermal.c';p.parent.mkdir();p.write_bytes(before.read_bytes())
        delta=verified(here/'0001-dsme-revisit-delayed-zones.patch','fcf226277dc04bd68360805dae5d8040f608dac568da9a5a2c87788995ce43b9')
        for flags,b in [([],sources[p.name]),(['-R'],before.read_bytes())]:
            subprocess.run(['git','apply',*flags],input=delta,cwd=td,env={'PATH':os.environ['PATH'],'GIT_CEILING_DIRECTORIES':str(Path(td).parent)},check=True,timeout=5)
            need(p.read_bytes()==b,'reverse')
    receipts={}
    for k in (1,2):
        a=d/f'build{k}';b=d/f'pack{k}'
        for folder,inp,h,recipe,scripts in [(a,sources,BUILDS[k-1],'compile.sh',buildscript['scripts']),
                                          (b,data(d,a.name),PACKS[k-1],'pack.sh',helpers)]:
            log=verified(folder/'build.log',h).decode()
            need((d/(folder.name+'.log')).read_text()==(folder/'transfer.log').read_text()+log+'\n','full session')
            need('error:' not in log and 'warning:' not in log and log.endswith('exit=0\n'),'build')
            exact(log,'boot='+BOOT,'end='+BOOT,'production_pid=7872','final_pid=7872','inputs.sha256: OK','input_archive=verified',
                  'private_build_cleaned=yes|rc=0')
            need(int(one(log,r'bat_deci_c=(\d+)$'))<350 and int(one(log,r'^after_temp=(\d+)$'))<350,'temperature')
            manifest=(folder/'inputs.sha256').read_bytes()
            pins={n:h for h,n in (x.split() for x in manifest.decode().splitlines())}
            for name,blob in inp.items():need(verified(folder/name,pins['source/'+name])==blob,name)
            need(verified(folder/'compile.sh',pins['compile.sh'])==(here/recipe).read_bytes(),recipe)
            ext,inner=scripts()
            need(verified(folder/'inside.sh',pins['inside.sh'])==inner.encode(),'isolation')
            need((folder/'invoke.sh').read_text()==ext.replace('MANIFEST_PIN',sha(manifest)),'envelope')
            receipts[folder.name]=dict(manifest=sha(manifest),transfer_s=rate(folder))
        c=(a/'build.log').read_text()
        exact(c,'scope=dsme-observer|jobs=1|cpu=0|units=1|vmem_kib=155648|caps=0',
              'exports=message_handlers,module_fini,module_init,','module_build=checked|active=0',OBSERVER+'  observer.so')
        need(c.splitlines().count('endpoint_is_dsme')==2 and c.splitlines().count('clock_gettime@GLIBC_2.17')==2,'runtime linkage')
        need(re.findall(r'Shared library: \[(.+?)\]',c)==['libc.so.6','ld-linux-aarch64.so.1']*2,'library dependencies')
        verified(a/'observer.so',OBSERVER)
        exact(log,'scope=packaging|cpu=0|caps=0|jobs=1|compiler=0|vmem_kib=196608',
            'private_packages=verified|pre=1|triggers=0|activation=0',
            '/etc/dsme/modules.conf|100644|'+CURRENT,'/etc/dsme/modules.conf|100644|'+NEW,
            '/usr/lib64/dsme/marble-iphb.so|100755|'+IPHB,'kernel-uname-r(7.2.8-marble-hadk2)')
        need(log.splitlines().count('/usr/lib64/dsme/marble-thermal.so|100755|'+OBSERVER)==2,'both packages')
        for name,pin,header in [('phone',CURRENT_RPM,NEWR),('hadk2',NEXT_RPM,ABIR)]:
            verified(b/(name+'.rpm'),pin)
            exact(log,pin+'  '+name+'.rpm',PRE+'  '+name+'.pre','package='+NAME+'-0.1-'+VERSIONS[name]+'.aarch64|'+header)
    for n in ('build','pack'):need(receipts[n+'1']['manifest']==receipts[n+'2']['manifest'],'matching inputs')
    return receipts
def lifecycle(log,mode):
    new=mode in ('fixed','repair')
    long=mode in ('repair','post')
    initial=mode=='quick'
    expected_beats=2 if initial else 29 if long else 24
    exact(log,'/usr/lib64/dsme/marble-thermal.so: OK','/usr/lib64/dsme/iphb.so: OK','/usr/sbin/dsme-server: OK',
        'drop: OK','enter.sh: OK','query: OK','receipt: OK','cleaned=yes|scope=private|status=0','phone_exit=0',
        f'scope=ram|mode={mode}|cpu_zones=13|thermal=real-readonly|bus=private|power=absent','log_begin','log_end')
    for s in ['boot='+BOOT+'|screen=4|system_bus=27:71','sleeps=0|fail=0','battery_temperature=i -9999',
              'core_temperature=i -9999','estimate_surface_temperature=i -9999',BASE+'  /usr/lib64/dsme/marble-thermal.so',
              'app=dsme-server|pid=328|start=297','app=mce|pid=335|start=301','app=lipstick|pid=14607|start=4401',
              'app=sensorfwd|pid=7872|start=2664','app=pulseaudio|pid=14539|start=4396']:
        need(log.splitlines().count(s)==2,s)
    run=one(log,r'^transaction=(marble-power-cycle\.\w{8})\|mode='+mode+r'$')
    t0=float(one(log,r'^start=(\d+\.\d+)\|mode='+mode+r'\|thermal_library='+(OBSERVER if new else BASE)+r'$'))
    _,pid_start=one(log,r'^private_dsme=(\d+)\|start=(\d+)\|mapped=1\|iphb=1\|watchdog=none$')
    end,count,start=one(log,r'^finished=(\d+[.]\d+)\|pongs=(\d+)\|start=(\d+)$')
    t1=float(end)
    need(pid_start==start and abs(int(start)*.01-t0)<.45,'same process')
    need(int(count)==expected_beats==log.count('IPHB: HEARTBEAT from HWWD'),'pipe ack')
    need(log.count('timerfd_create: Operation not permitted')==1,'no wake capability')
    need(log.count('dispatch 2000ms timer at module: /usr/lib64/dsme/marble-thermal.so')==(3 if initial else 30),'fast retry')
    need(log.count('dispatch 1ms timer at module: /usr/lib64/dsme/marble-thermal.so')==(3 if new else 1),'opportunistic retry')
    need(log.count('EVENT HEARTBEAT@/usr/lib64/dsme/marble-thermal.so')==(expected_beats if new else 0),'private listener')
    if mode=='repair':
        exact(log,'pair=hadk2.8|module_payload_only=1|kernel_changed=0|installed=0','iphb_mapped='+IPHB,
            'staged.rpm: digests OK','etc/dsme/modules.conf: OK','usr/lib64/dsme/marble-thermal.so: OK',
            'usr/lib64/dsme/marble-iphb.so: OK')
    visible=float(one(log,r'^real_battery_visible=(\d+[.]\d+)\|type=sysfs$'))
    need((4<visible-t0<7) if initial else (65<visible-t0<69),'late input')
    samples=re.findall(r'^sample=(\w+)\|uptime=(\d+[.]\d+)\|cpu=\((-?\d+),\)\|battery=\((-?\d+),\)\|surface=\((-?\d+),\)\|peak_mC=(\d+)\|ref_dC=(\d+)\|pongs=(\d+)$',log,re.M)
    labels=(['initial','before','short'] if initial else
            ['initial','hold4','hold10','hold15','before','visible2','visible4','visible6','visible8'])
    if long:labels+=['hidden1','hidden2','hidden3','restored1','restored2']
    need(len(samples)==log.count('sample=') and [a[0] for a in samples]==labels,'states')
    ack=[0,1,2] if initial else [0,4,10,15,16,18,20,22,24]+([25,26,27,28,29] if long else [])
    need([int(r[-1]) for r in samples]==ack,'sample order')
    td=t0;first=None
    for name,t,celsius,bat,skin,peak,ref,_ in samples:
        t=float(t)
        need(td<t<=t1 and int(skin)==-9999,'temperature validity')
        td=t
        if name in ('hidden3','restored1'):need(int(celsius)==-9999,'incomplete CPU set')
        else:need(abs(int(celsius)*1000-int(peak))<=2500,'CPU sample')
        if t>visible and (new or initial):
            if first is None:first=(t,int(bat))
            need(int(bat)==(int(ref)+5)//10,'rounded battery')
        else:need(int(bat)==-9999,'missing input')
    if new or initial:
        need(first and first[0]-visible<9,'first observed response')
        marker='thermal object: battery: temperature='+str(first[1])+' status=NORMAL'
        need(log.count(marker)==1 and 'dispatch 1ms timer' not in log.split(marker)[1],'stop discovery')
    else:
        need('thermal object: battery: temperature=' not in log and t1-visible>30,'original observer gap')
    extra={}
    if long:
        hidden=float(one(log,r'^private_cpu_hidden=(\d+[.]\d+)\|raw_mC=\d+$'))
        restored=float(one(log,r'^private_cpu_restored=(\d+[.]\d+)\|raw_mC=\d+$'))
        need(hidden<float(samples[-5][1])<float(samples[-3][1])<restored<float(samples[-2][1]),'visibility order')
        exact(log,'lifecycle=complete|clock_alarm=unavailable|no_real_suspend=1')
        need(log.count('core: check again in 60 to 120 seconds')==2 and log.count('core: check again in 5 to 10 seconds')==1,'IPHB backoff')
        need(log.count('thermal object: core: temperature request failed')==1 and log.count('thermal object: core: temperature=')==2,'recovery')
        need(5<=td-restored<=11,'recovery time')
        extra=dict(missing_detected_s=round(float(samples[-3][1])-hidden,2),cpu_return_s=round(td-restored,2),recovered_C=int(samples[-1][2]))
    return dict(role=mode,transaction=run,beats=expected_beats,dsme_start=int(start),samples=len(samples),revealed_s=round(visible-t0,2),
        duration_s=round(t1-t0,2),observed_after_s=round(first[0]-visible,2) if first else None,
        first_battery_C=first[1] if first else None,**extra)
def control_attempts(log,mode):
    tokens=['app=dsme-server','/usr/sbin/dsme-server: OK','cleaned=yes','real_battery_visible=',
            'thermal=real-readonly','sample=before','sample=initial','finished=', 'timerfd_create: Operation not permitted',
            'HEARTBEAT from HWWD','dispatch 2000ms timer','dispatch 1ms timer','phone_exit=0','watchdog=none','surface=(-9999,)']
    if mode in ('post','repair'):tokens+=['private_cpu_restored','core: temperature request failed','lifecycle=complete',
            'sample=restored2','sample=hidden3','core: check again in 5 to 10 seconds']
    if mode in ('fixed','repair','quick'):tokens+=['thermal object: battery: temperature=']
    if mode=='repair':tokens+=['pair=hadk2.8','iphb_mapped=','staged.rpm: digests OK']
    for k in tokens:
        need(k in log,k)
        try:lifecycle(log.replace(k,'[missing]',1),mode)
        except ValueError:pass
        else:raise ValueError('accepted bad '+k)
    return len(tokens)
def check_pair(t):
    exact(t,'mount_view=private|headers=795|rpm_db=/var/lib/rpm',
          'input='+NAME+'-0.1-1.aarch64|'+PRIOR,
          'input='+NAME+'-0.1-1.current2.aarch64|'+NEWR,
          'input='+NAME+'-0.1-1.hadk2.8.aarch64|'+ABIR,
          'guard=wrong_abi_refused','phone.rpm.pre: OK',
          'guard=modified_retained|pre=executed|headers=795','upgrade=pass|real_pre=1|changed=1|triggers=disabled',
          'downgrade=pass|real_pre=1|restored=795|triggers=disabled','original=unchanged|headers=795|root=temporary|activated=0',
          'cleanup=0|live=unchanged','phone_exit=0',
          'boot='+BOOT+'|dsme=328|mce=335|pulse=14539|ui=14607')
    need(t.count('error:')==1 and 'error: %prein('+NAME+'-0.1-1.current2.aarch64) scriptlet failed, exit status 1' in t,'negative pre')
    need(t.count('dsme/marble-thermal.so: OK')==3 and t.count('dsme/startup.so: OK')==2,'three copies')
    order=re.findall(r'^check_pair=adaptation-marble-dsme-temperature-0.1-(.+?)\.aarch64\|([0-9a-f]+)$',t,re.M)
    need(order==[('1',PRIOR),('1.current2',NEWR),('1',PRIOR)],'upgrade/downgrade')
    return {'old':PRIOR,'new':NEWR,'wrong_kernel_refused':True,'local_edit_preserved':True,
            'preinstall_executed':True,'triggers':False,'header_count':795,'production_changed':False}
def installed(d):
    stage=d/'current1'
    t=verified(stage/'trial.log','ce3bf1cc5b26d4cbfeb6da1c6c97c320ceef89e4457440d3901a9223ce9aa54e').decode()
    with tempfile.TemporaryDirectory() as tmp:
        key=Path(tmp)
        assemble_current(d,key)
        for f in key.iterdir():need(f.read_bytes()==(stage/f.name).read_bytes(),f.name)
    for tok in ('upgrade=pass','downgrade=pass','guard=wrong_abi','guard=modified','input='+NAME,'mount_view=','phone_exit=0','error: %prein'):
        try:check_pair(t.replace(tok,'wrong',1))
        except ValueError:pass
        else:raise ValueError('accepted bad RPM receipt '+tok)
    return check_pair(t)
def summary(d):
    out=[]
    negatives=8
    for i,(mode,h) in enumerate(RECORDS,1):
        folder=d/f'run{i}'
        log=verified(folder/'trial.log',h).decode()
        with tempfile.TemporaryDirectory() as scratch:
            tmp=Path(scratch)
            assemble(d,tmp,mode,d/'build1/observer.so' if mode in ('fixed','repair') else None)
            for p in tmp.iterdir():
                b=p.read_bytes()
                if i==1 and p.name=='query':b=b.replace(b'tail -214',b'tail -92')
                if i==1 and p.name=='receipt':
                    b=b.replace(sha((tmp/'query').read_bytes()).encode(),sha((folder/'query').read_bytes()).encode())
                if i==1 and p.name=='phone.sh':
                    b=b.replace(sha((tmp/'receipt').read_bytes()).encode(),sha((folder/'receipt').read_bytes()).encode())
                need(b==(folder/p.name).read_bytes(),(mode,p.name))
        out.append(lifecycle(log,mode))
        negatives+=control_attempts(log,mode)
    need(len({t['dsme_start'] for t in out})==len({t['transaction'] for t in out})==5,'fresh starts')
    return {'boot':BOOT,'builds':build_proof(d),'observer':OBSERVER,'phone_rpm':CURRENT_RPM,
            'hadk2_rpm':NEXT_RPM,'hardware_thermal_inputs':14,'pressure_induced':False,
            'record_controls':negatives,'scenarios':out,'private_heartbeats':sum(t['beats'] for t in out),
            'temperature_queries':sum(t['samples'] for t in out),'surface_proven':False,
            'real_suspend':False,'actual_hw_watchdog':False,'current_root':installed(d),'installed_in_production':False,
            'policy_changed':False,'release_accepted':False}
if __name__=='__main__':
    print(json.dumps(summary(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
