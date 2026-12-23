#!/usr/bin/env python3
"""Recheck the low-rate MCE build and the service-isolated sensor trials, offline."""
from pathlib import Path
import json,re,sys,runpy,tempfile
from headers import check,digest
from verify import one,exact,BOOT
from policy import make,ORIGINAL,CANDIDATE,here,sha
from policy_trial import compose,RPM,MCE
from mce_abi import compare

MCE_BASE='/usr/libexec/marble-official/mce/mce'
CASES={'absent2':'candidate','absent3':'control','fixture3':'candidate','sensor2':'candidate',
       'pkg-absent1':'package','pkg-fixture1':'package','pkg-sensor1':'package'}
def snapshots(text):
    raw=re.findall(r'^lux=(\d+)\|\(\(uint64 (\d+), uint32 (\d+)\),\)$',text,re.M)
    check([int(i) for i,*_ in raw]==list(range(1,10)),'nine snapshots')
    return [(int(t),int(v)) for _,t,v in raw]
def records(d,tag):
    files=list(d.glob('mce-'+tag+'-20261219-??????.log'))
    check(len(files)==1,tag)
    return files[0]
def transitions(values):
    return [v for i,v in enumerate(values) if i==0 or v!=values[i-1]]
def package(s):
    for path,n in {'/usr/lib64/sensord-qt5/libalssensor-qt5.so':3,'/usr/lib64/marble-als/libalssensor-qt5.so':1,
                   '/usr/lib64/libsensordatatypes-qt5.so.1':2,'/usr/lib64/libsensorfw-qt5.so.0':2,
                   '/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so':1}.items():
        check(s.splitlines().count(path+': OK')==n,'provider '+path)
    exact(s,'wrong_abi=refused|driver_dependency=checked','/etc/mce/92-marble-dt2w-scale.ini: FAILED',
          'preflight=refused|case=wrong-touch-scale|headers=795|files_unchanged=1',
          'entrypoint=package|reload=0|production=untouched',
          'ExecStart=/usr/sbin/mce --systemd','BindReadOnlyPaths='+MCE_BASE+':/usr/sbin/mce',
          'ExecStart=','ExecStart='+MCE+' --systemd',
          'sensor_rpm=installed|scope=private|headers=795|unchanged=794|pre=executed|triggers=0',
          'downgrade=clean|old_bind=retained|new_dropin=absent|new_exe=absent',
          'sensor_rpm=restored|scope=private|headers=795|pre=executed|files=identical|live_unchanged=1',
          'mce-private: OK','start.conf: OK','transaction.sh: OK','libalssensor-qt5.so: OK','libqtsensors_sensorfw.so: OK',
          '/etc/mce/92-marble-dt2w-scale.ini: OK','/usr/lib/systemd/system/mce.service: OK',
          'adaptation-marble-sensorfw-als-0.15.3-3.aarch64|c08d0993d69bea3d85b64832de58d224b5f50f08',
          'adaptation-marble-sensorfw-als-0.15.3-3.hadk2.6.aarch64|90817fb811496a426817bee7397a2fdc25f89bed')
    for need in ('kernel-uname-r(7.2.8-marble-hadk2)','adaptation-marble-halium-official-std = 0.1-19.hadk2.2',
                 'adaptation-marble-halium-sensors = 0.1-56.hadk2.2'):
        check(need+' is needed by adaptation-marble-sensorfw-als-0.15.3-3.hadk2.6.aarch64' in s,need)
    config=here.parents[1]/'mce/93-marble-memory.ini'
    check(digest(config)=='87f225f6ca05179e05f0829525a76c7e07b50a734b7ed7c53b46cf91b863e00b','configured modules')
    modules=one(config.read_text(),r'^Modules=(.+);$').split(';')
    check(len(set(modules))==len(modules)==24,'known set')
    check(re.findall(r'^resolved=(.+)\|image=(.+)$',s,re.M)==[(m,k) for k in [MCE_BASE,MCE] for m in modules],'module link order')
    for exe in [MCE_BASE,MCE]:exact(s,'link_load='+exe+'|count=24|initialize_modules=0')
def observe(s,kind,variant):
    hardware=kind=='sensor'
    mode='absent' if kind=='absent' else 'both'
    image=ORIGINAL if variant=='control' else CANDIDATE
    for line in ('boot='+BOOT,'mce=335','sensorfwd=7872','dsme-server=328','pulseaudio=14539','lipstick=14607','usb_moded=994',
                 'failures=0','screen=4','socket=/run/sensord.sock|inode=4750','socket=/run/dbus/system_bus_socket|inode=71',
                 'service=marble-halium-sensor-hal|MainPID=2806|NRestarts=0|ActiveState=active|',
                 'service=marble-halium-sensor-registry|MainPID=1735|NRestarts=0|ActiveState=active|',
                 'service=sensorfwd|MainPID=7872|NRestarts=0|ActiveState=active|'):
        check(s.splitlines().count(line)==2,line)
    exact(s,'case='+mode,'endcase='+mode,'isolation='+mode+'|host_bus=absent|net=lo|sysfs=0|hal=0|input=0',
          'private_light='+mode+'|power=absent|display=absent|bus=isolated',
          'private_view=complete|system_bus_used=0|fixture_input='+str(int(not hardware)),
          'isolated_mce=complete|display_hardware=0','cleanup=0',ORIGINAL+'  '+MCE_BASE,
          'bb663ece77d66a47703754abfa764dfa216b46513141c6a29e46ea85d15f9e45  /usr/lib64/mce/modules/filter-brightness-als.so',
          '13df473e44209d3491db8d716ab0a914823679b913d74f1101ec5e7a895249e0  /usr/lib64/mce/modules/marble-light-check.so',
          'f53dcb76c2f882807adba37d1ff4de890f2cb4859bbad750bc075670e702bab0  /etc/mce/20als-defaults.ini')
    check(re.findall(r'^module=(.+)$',s,re.M)==['/usr/lib64/mce/modules/'+m+'.so' for m in ['filter-brightness-als','marble-light-check']],'test modules')
    one(s,r'^private_image='+image+r'\|pid=\d+\|caps=0\|binder=0$')
    one(s,r'^daemon=\d+\|channel=5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96$')
    check(re.fullmatch(r'phone_probe_exit=0\|log=[\w.-]+',s.splitlines()[-1]),'probe exit')
    if variant=='package':package(s)
    run=one(s,r'^run=(marble-als-live[.]\w+)$')
    bus=snapshots(s)
    obs=[tuple(map(int,x)) for x in re.findall(r'^als_observe=(\d+)\|target=(\d+)\|active=(\d+)\|available=1\|raw=(-?\d+)\|filtered=(-?\d+)\|setting=50\|out=(\d+)$',s,re.M)]
    check([row[0] for row in obs]==list(range(1,37)),'observation count')
    check(all(row[1:]==(0,0,-1,400,50) for row in obs[:3]) and obs[3][1:]==(5,0,400,400,55),'initial state')
    check(all(row[1:3]==(5,1) for row in obs[4:31]) and all(row[1:]==(1,0,-1,-1,50) for row in obs[31:]),'active and release')
    active=obs[4:31]
    values=transitions([row[-1] for row in active])
    filtered=transitions([row[-2] for row in active])
    raw=transitions([row[-3] for row in active])
    check(all((row[-2],row[-1]) in {(400,55),(0,5),(2500,100)} for row in active),'brightness transfer')
    check(filtered==raw,'filtered sequence')
    check(bus[-1]==(0,0),'subscription cache not reset')
    stamp=None
    if kind=='absent':
        check(not any(t or v for t,v in bus) and 'policy_input=' not in s and 'als_event=' not in s,'nonempty')
        check(values==([5] if variant=='control' else [55]),'missing source')
    elif hardware:
        pid=one(s,r'^als_open=tcs3701\|pid=(\d+)\|uid=100000$')
        stamp=int(one(s,r'^als_event=1\|monotonic_us=(\d+)\|lux=0$'))
        exact(s,'als_closed=1|samples=1|pid='+pid,'Child '+pid+' died with code 0')
        check(stamp>0 and bus[:-1]==[(stamp,0)]*8 and 'policy_input=' not in s and s.count('als_event=')==1,'sample path')
        check(values==[5],'true zero lux')
    else:
        seq=[(int(t),int(v)) for v,t in re.findall(r'^policy_input=(\d+)\|t=(\d+)$',s,re.M)]
        check([v for t,v in seq]==[0,2500,0] and 0<seq[0][0]<seq[1][0]<seq[2][0] and transitions(bus[:-1])==seq,'fixture timestamps')
        check(values==[55,5,100,5] and 'als_event=' not in s,'fixture output')
        exact(s,'fixture_peer=closed')
    return dict(run=run,kind=kind,version=variant,active_outputs=values,observations=len(obs),released=True,reader_timestamp_us=stamp)

def seconds(t):
    h,m,s=map(int,t.split(':'))
    return h*3600+m*60+s
def build(d):
    import build as runner
    abi=compare(d)
    check(abi==json.loads((d/'abi14-final.json').read_text()),'ELF comparison')
    src=runpy.run_path(str(here/'mce-source.py'))
    defs=src['PATCHED']
    m=d/'build14'
    rejected=d/'build13'
    check('too many arguments to function' in (rejected/'build.log').read_text() and not (rejected/'mce-private').exists(),'negative build')
    check('libgomp.so.1: cannot open' in (d/'build15/build.log').read_text(),'packager incomplete')
    with tempfile.TemporaryDirectory(dir=d) as tmp:
        files=src['inputs'](d,Path(tmp))
        for k,f in files.items():
            if k.startswith('source/'):check(digest(m/'mce-source'/k[7:])==digest(f),k)
    check({k for k in defs if digest(rejected/'mce-source'/k)!=defs[k]}=={'multitouch.h','multitouch.c','event-input.c'},'unexpected rejected source')
    check(digest(m/'compile.sh')==digest(here/'mce-build.sh'),'C recipe')
    for n in [14,16,17]:
        folder=d/('build'+str(n));c=n==14
        runner.names=['mce-private'] if c else ['current.rpm','hadk2.rpm']
        invoke,inside=runner.scripts()
        mf=folder/'inputs.sha256'
        pin='08000a1f1b61a76d4f68ba9637bc0e9067c114e2539efdbdf0a6d4124025a9d5' if c else 'b36ae39f37ff17132304ff304b532e6f3987fddace839df2ddf52f108600a4c0'
        check(digest(mf)==pin and invoke.replace('MANIFEST_PIN',pin)==(folder/'invoke.sh').read_text(),'manifest invocation')
        check((folder/'inside.sh').read_text()==inside and 'taskset -c 0 nice -n 19' in invoke,'CPU cap')
        check(digest(folder/'compile.sh')==digest(here/('mce-build.sh' if c else 'pack-policy.sh')),'recipe')
        parts=runner.pack_inputs(d) if not c else {}
        for entry in mf.read_text().splitlines():
            h,k=entry.split('  ')
            if k in ['inside.sh','compile.sh']:path=folder/k
            elif not c:path=parts[k]
            elif k.startswith('source/'):path=m/'mce-source'/k[7:]
            else:
                check(k.startswith('tools/'),'unexpected path')
                path=d/'headers'/k[6:]
                if not path.is_file():path=d.parent/'usb-supply-20261219'/k
            check(digest(path)==h,k)
        text=(folder/'build.log').read_text()
        exact(text,'boot='+BOOT,'end='+BOOT,'production_pid=7872','final_pid=7872','inputs.sha256: OK','input_archive=verified',
              'private_build_cleaned=yes|rc=0','exit=0')
        temp=int(one(text,r'^admission=idle\|cpu=0\|nice=19\|bat_deci_c=(\d+)$'))
        check(max(temp,int(one(text,r'^before_temp=(\d+)$')),int(one(text,r'^after_temp=(\d+)$')))<350,'temperature')
        size,elapsed=one((folder/'transfer.log').read_text(),r'^archive_bytes=(\d+)\|seconds=([\d.]+)\|rate_limit=1048576$')
        check(0<int(size)<=1048576*float(elapsed),'transfer cap')
        if not c:
            exact(text,'scope=packaging|cpu=0|caps=0|jobs=1|compiler=0|vmem_kib=196608',
                'package=adaptation-marble-sensorfw-als-0.15.3-3.aarch64|c08d0993d69bea3d85b64832de58d224b5f50f08',
                'package=adaptation-marble-sensorfw-als-0.15.3-3.hadk2.6.aarch64|90817fb811496a426817bee7397a2fdc25f89bed',
                *[RPM[x]+'  '+x for x in runner.names])
            continue
        exact(text,'warnings=0','scope=native-mce|cpu=0|net=lo|caps=0|input=none','13.5.0',
              'mce_guard=compiled|deps=identical|touch_scale_cases=12',CANDIDATE+'  mce-private')
        seq=re.findall(r'^unit=(\d+)\|file=(\S+)\|time=(\d\d:\d\d:\d\d)$',text,re.M)
        check([int(i) for i,k,t in seq]==list(range(1,32)),'build order')
        check([k for i,k,t in seq]==(m/'mce-source/core.lst').read_text().splitlines(),'core files')
        start=seconds(one(text,r'^paced_build=begin\|jobs=1\|gap_seconds=1\|vmem_kib=220000\|time=(\d\d:\d\d:\d\d)$'))
        end=seconds(one(text,r'^paced_build=end\|time=(\d\d:\d\d:\d\d)$'))
        times=[start]+[seconds(t) for i,k,t in seq]+[end]
        check(all(0<a-b<12 for a,b in zip(times[1:],times)) and end-start==64,'paced steps')
        matches=re.findall(r'^mce_matcher scale=(\d+) offset=(\d+) recognized=(\d+)$',text,re.M)
        check(matches==[(str(scale),str(gap),str(int(gap<=100*scale))) for scale in (1,10) for gap in (0,150,200,300,400,1100)],'touch regression')
    return dict(native_builds=1,packaging_runs=2,source_units=31,seconds=end-start,vmem_kib=220000,jobs=1,cpu=0,
                compiler_warnings=0,dt2w_cases=12,shared_libs=len(abi['libraries']),preserved_exports=abi['symbols_preserved'],
                data_relocations=len(abi['copy_relocations_changed_to_imports']),sha256=CANDIDATE)
def baseline(d):
    notes=[records(d,'quiet-'+x).read_text() for x in ('before','after')]
    seen=[]
    for s in notes:
        exact(s,'boot='+BOOT+'|os=5.3.0.26|kernel=7.2.8|arch=aarch64','installed=adaptation-marble-native-aw88263s-0.1-11.aarch64',
            'installed=adaptation-marble-sensorfw-als-0.15.3-1.aarch64','display=s "off"','screen=4','service_failures=0','build_slot=idle',
            ORIGINAL+'  /proc/335/exe',ORIGINAL+'  '+MCE_BASE)
        ids=re.findall(r'^identity=([^|]+)\|pid=(\d+)\|start=(\d+)$',s,re.M)
        check([k for k,_,_ in ids]==['mce','sensorfwd','dsme-server','pulseaudio','lipstick','usb_moded'],'services')
        seen.append(ids)
    check(seen[0]==seen[1],'service changed')
    audio=records(d,'quiet-audio11').read_text()
    exact(audio,'boot='+BOOT,'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    check(len(set(re.findall(r'^([-.a-z0-9]+[.]ko): OK$',audio,re.M)))==6,'audio modules')
    return {k:[int(p),int(t)] for k,p,t in seen[0]}
def verify(d):
    cases=[];faults=0
    compiler=build(d)
    processes=baseline(d)
    for tag,v in CASES.items():
        source=records(d,'low-'+('' if v=='package' else v+'-')+tag)
        kind=re.sub('[0-9]+$','',tag.replace('pkg-',''))
        flags=(kind=='sensor',kind=='absent')
        data,cmd=compose(d,*flags) if v=='package' else make(d,*flags,'--'+v)
        check(digest(d/(tag+'.tar'))==sha(data) and (d/(tag+'.sh')).read_text()==cmd,'replay '+tag)
        text=source.read_text()
        check(text.endswith('phone_probe_exit=0|log='+source.name+'\n'),'log identity')
        cases.append(observe(text,kind,v))
        if v!='package':continue
        wrong=['mce=335','screen=4','failures=0','host_bus=absent','cleanup=0','caps=0','binder=0','phone_probe_exit=0',
            'preflight=refused','old_bind=retained','unchanged=794','files=identical','start.conf: OK','link_load=','resolved=display',
            'libalssensor-qt5.so: OK','\nlibalssensor-qt5.so: OK','private_image=','wrong_abi=refused','als_observe=6|','lux=2|','new_exe=absent']
        if kind=='sensor':wrong+=['als_open=tcs3701','als_event=1','als_closed=1','uid=100000','Child ']
        elif kind=='fixture':wrong+=['policy_input=2500','fixture_peer=closed','out=100']
        else:wrong+=['raw=400|filtered=400|setting=50|out=55\nals_observe=7']
        for token in wrong:
            check(token in text,token)
            try:observe(text.replace(token,'REMOVED',1),kind,v)
            except ValueError:faults+=1
            else:raise ValueError('missed corruption '+token)
    check(len({x['run'] for x in cases})==7,'unique runs')
    check(len({x['reader_timestamp_us'] for x in cases if x['kind']=='sensor'})==2,'reused hardware sample')
    return dict(boot=BOOT,audio=11,processes=processes,build=compiler,packages=RPM,
        trials=cases,negative_cases=faults,observation_points=sum(x['observations'] for x in cases),private_rpm_upgrades_and_downgrades=3,
        released_headers=795,linked_modules_each=24,actual_test_modules=['filter-brightness-als','marble-light-check'],
        loaded_into_production=False,production_hal_accepted=False,real_brightness_change=False,hadk98=False,
        hadk2_rpm_on_old_kernel='rejected',hadk2_device_activated=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
