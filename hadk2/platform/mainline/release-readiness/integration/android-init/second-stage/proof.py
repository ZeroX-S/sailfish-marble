#!/usr/bin/env python3
"""Re-evaluate exact, private, second-stage init evidence without a phone."""
import json, sys, runpy, re
from pathlib import Path
from runner import stage, src, checked, sha, need, manifest
from validate import one, exact, health, progress, BOOT, TEMPLATE, RPM, HEADER, CONFIG
PINS={
 19:('1','health','ab5b6685b8bc29b8210232fa8f1ca09f4b67b5e4c5f1298048bfb39ada81554a'),
 20:('1','stock','54e5911a48fdfefa16746cfe5451ae98a688d2e05b30c614e16fae9c92359f21'),
 21:('1','named','32ab517fcc81f7bf28102d22c473cd45740e038da7641ff44e4f3db3a60a4a23'),
 22:('2','health','6e4a1f8e9318a3ccad7b4dca87a8965c746a2bf59f818b6037302d9d36c170fc'),
 23:('2','named','10dd21f6af23acf053f0ab41590cf466e54c9076d98a50bdbcaa33ceca0da41c')}
PROCS={'lipstick':(14607,4401),'pulseaudio':(14539,4396),'mce':(335,301),
 'sensorfwd':(28900,7980384),'usb_moded':(994,853),'hwservicemanager':(1480,1486),'dsme-server':(328,297)}
P21='android.hardware.health@2.1::IHealth/default'
P20=P21.replace('2.1','2.0')
SERVICE='/vendor/bin/hw/android.hardware.health@2.1-service'
MANAGER='/system/bin/hwservicemanager'
RULE='vendor/etc/init/android.hardware.health@2.1-service.rc'
V9='183f34902ec6d14ada70658e4e883663d05146a000b97ceb3b8e3cc19b2cddec'
STOCK='aa3631c26bbb5468694bc52928f0be2667ab0958629a7914bed9e8ec28dc0b3c'
def original(log):
    rows=[f'boot={BOOT}|lxc=1445',*(f'process={k}|pid={p}|start={t}' for k,(p,t) in PROCS.items()),
          'host=kernel/kptr_restrict|value=2','host=vm/mmap_rnd_bits|value=18','host=vm/mmap_rnd_compat_bits|value=11',
          'host_pidns=pid:[4026531836]|host_userns=user:[4026531837]|host_init_start=1426',
          CONFIG+'  /run/marble-halium/android.conf',TEMPLATE+'  /usr/libexec/marble-official/start-android']
    need(log.splitlines()[:len(rows)]==rows and log.count('\n'.join(rows)+'\n')==2,'host continuity')
    need(log.endswith('phone_exit=0\n') and log.count('phone_exit=')==1,'outer cleanup')
def snapshots(log,mode,revision=9,rule=V9):
    original(log)
    exact(log,'isolation=cpu0|nice=19|net=lo|tmpfs_mib=72','SHA256SUMS: OK','policy.rpm: digests OK',
          'stage=prepared|inputs=217|files=41|config=separate|activation=0','selector=pass|defaults=3|explicit=1|rejected=6',
          'cleanup=0|activated=0|host_config_changed=0','private_exit=clean|policy=verified|test_users=0|host_properties=absent',
          'boundary=verified|files=217|hardware=unchanged|real_binder_opened=0|live_init_modified=0',
          'boundary=private|real_sysctl=0|real_control=0|block=0|audio=0|init=original|dispatch=absent',
          'root=stage2|prior=detached|exe=/bin/busybox','mount_reentry=verified','selectors=marble:ukee',
          'private_pid=1|uid_map=0:500000:65536|gid_map=0:500000:65536|nnp=1|cap=00000120f5b4edff|network=lo',
          'odm/etc/vintf/manifest_marble.xml: OK','vendor/etc/vintf/manifest_ukee.xml: OK',
          'vendor/etc/vintf/manifest/android.hardware.health@2.1.xml: OK',
          'vendor/etc/vintf/manifest/c2_manifest_vendor.xml: OK','vendor/etc/vintf/manifest/c2_manifest_vendor_audio.xml: OK',
          'android_log=4|hwservicemanager|getDeviceHalManifest: Successfully processed VINTF information',
          'android_log=4|hwservicemanager|getFrameworkHalManifest: Successfully processed VINTF information',
          'root_ready=true|other_ready=true|other_api=32','writer=android_init|socket=private',
          (STOCK if mode=='stock' else rule)+'  '+RULE,
          '5bf3ed6b02ef249bf3dffc5cd183754d3eb687f7258fb79fc2ae4ce3af48b169  system/bin/on-post-data.sh',
          '66217818b9c7c2b1447f60df2c66ba5ab373f102922c8becbe5991fa4394ac17  vendor/etc/init/ipacm.rc',
          '6a80b924f4088f482b3bdd96fcc1586746ff45ab38b5d09d7b594094c00143b0  vendor/etc/init/android.hardware.boot@1.2-service.rc',
          '2122b07184c23bc6ac3fd0e68c7e84ef4265b2db8ff20bb0658ae870d33153c9  system/etc/init/init.halium.rc',
          'before=blocked|booting=1|phh=0|vendor=0|system=0','after=/data/vendor_de/0/fpdata|owner=1000:1000:700',
          'after=/data/system/users/0/fpdata|owner=1000:1000:700','firmware_phase=complete|booting=0|phh=1|bootctl=absent|ipacm=absent|post_data=returned',
          'observer_exit=0','waiter=137','probe=complete|mode='+('health' if mode=='capacity' else mode),'<6>init: init second stage started!',
          '<6>init: SetupMountNamespaces done',*('marker='+k+'|1' for k in ('early','initialized','entered','release','firmware')),'marker=done|ok')
    need(log.splitlines().count('vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so: OK')==(1 if revision==9 else 2),'donor and mounted library pins')
    if revision==9:
        exact(log,'policy_unpublished=1|owned=42','read_only=21|private_proc=1','stage2='+mode+'|policy=9|files=41|checked_inputs=16',
             'payload=adaptation-marble-init-policy-0.1-1.hadk2.9.aarch64|'+HEADER,
             'policy_published=1|inputs=217|mounts=41|owner=0:0:700|base_unchanged=1')
    need(not re.search(r'link_check=failed|<2>init|android_log=7|[Ss]egmentation fault|received signal|FAILED|Could not execv|restarting',log),'crash or invalid evidence')
    init,ns,stamp=one(log,r'^reaping=(\d+)\|pidns=(pid:\[\d+\])\|ticks=(\d+)\|uid=500000\|local_pid=1$')
    need(int(init)>1 and ns!='pid:[4026531836]' and ns==one(log,r'^namespace=pid\|(.+)$') and one(log,r'^namespace=user\|(.+)$')!='user:[4026531837]','isolated init')
    phases=re.findall(r'^init_phase=(\w+)\|start=(\d+)\|uid=0\|ticks=([\d.]+)$',log,re.M)
    need([p for p,_,t in phases]==['before','after','final'] and all(x==stamp for _,x,_ in phases),'stale init')
    times=[float(t) for _,_,t in phases]
    need(int(stamp)/100<times[0]<times[1]<times[2],'phase clock')
    sockets=re.findall(r'^private_prop=(\d+:\d+)\|api=32\|board=marble\|coldboot=true$',log,re.M)
    need(len(sockets)==3 and len(set(sockets))==1,'property owner')
    order=['processing action (late-init)','processing action (post-fs-data) from (/system/etc/init/hw/',
           'processing action (post-fs-data) from (/system/etc/init/init.halium.rc',
           "starting service 'exec 1 (/system/bin/on-post-data.sh)'", 'exited with status 0 waiting took',
           'processing action (post-fs-data) from (/vendor/etc/init/ipacm.rc','processing action (firmware_mounts_complete)']
    need(all(log.count(item)==1 for item in order) and [log.index(x) for x in order]==sorted(log.index(x) for x in order),'init actions')
    pid=one(log,r"^<6>init: SVC_EXEC service 'exec 1 \(/system/bin/on-post-data.sh\)' pid (\d+) .*started; waiting[.]{3}$")
    seconds=float(one(log,r"^<6>init: Service 'exec 1 \(/system/bin/on-post-data.sh\)' \(pid "+pid+r"\) exited with status 0 waiting took ([\d.]+) seconds$"))
    need(0<seconds<times[1]-times[0]+.02,'exec wait')
    return dict(run=one(log,r'^run=(mbl-estage[.]\w{8})$'),start_ticks=int(stamp),end_s=times[2],post_data_s=seconds)
def binder(log,mode):
    dev={}
    for v,owner in [('local','501000'),('public','0'),('inside','1000')]:
        rows=re.findall('^'+v+r'_node=(\w+)\|id=([0-9a-f]+:[0-9a-f]+)\|dev=(\d+)\|owner='+owner+'$',log,re.M)
        need([a for a,b,c in rows]==['binder','hwbinder','vndbinder'] and len(set(c for a,b,c in rows))==1,v)
        dev[v]=rows
    need(dev['local']==dev['inside'] and len({n for _,n,_ in dev['local']+dev['public']})==6 and dev['local'][1][2]!=dev['public'][1][2],'shared binder')
    info=re.findall(r'^actual=(manager|service)\|host_pid=(\d+)\|private_pid=(\d+)\|start=(\d+)\|hwbinder=(\S+)\|dev=(\d+)$',log,re.M)
    need([t[0] for t in info]==(['manager'] if mode=='stock' else ['manager','service']),'active process set')
    exact(log,'verified_handles='+str(len(info)))
    need(all(len(set(t[j] for t in info))==len(info) for j in (1,2,3)),'actor uniqueness')
    for who,host,pid,tick,node,fs in info:
        name,path,count=('hwservicemanager',MANAGER,2) if who=='manager' else ('health-hal-2-1',SERVICE,3)
        need((node,fs)==dev['inside'][1][1:],'binder usage')
        need(log.count('instance='+path+'|pid='+pid+'|ticks='+tick+'|parent=1|uid=1000|caps=0|nnp=1\n')==count and log.count('actor='+name+'|pid='+pid+'|state=running|t=')==count,'matched actor')
    return info
def readback(chunk):
    # lshal includes two observations: an older one-line summary and a
    # separate getHealthInfo reply. Compare each with the same reference.
    ref_list=re.findall(r'^reference=(\w+)\|(.+)$',chunk,re.M)
    refs=dict(ref_list)
    payload=one(chunk,r'^getHealthInfo -> ([^\n]+)$')
    fields=re.findall(r'\.([a-zA-Z0-9]+) = ([^,{}]+)',payload)
    values=dict(fields)
    need(len(fields)==len(values) and len(ref_list)==len(refs)==12,'sample integrity')
    keys={'capacity':'batteryLevel','status':'batteryStatus','health':'batteryHealth','present':'batteryPresent',
        'temp':'batteryTemperature','voltage_now':'batteryVoltage','current_now':'batteryCurrent',
        'charge_counter':'batteryChargeCounter','cycle_count':'batteryCycleCount','charge_full':'batteryFullCharge',
        'charge_full_design':'batteryFullChargeDesignCapacityUah','technology':'batteryTechnology'}
    need(refs.keys()==keys.keys(),'source coverage')
    for k,v in keys.items():
        val=refs[k]
        if k in ('status','health'):val=val.upper()
        if k=='voltage_now':val=str(int(val)//1000)
        if k=='technology':val='"'+val+'"'
        need(values.get(v)==val,'readback '+k)
    exact(chunk,'power_ref=qcom-battmgr-wls|online=0','power_ref=qcom-battmgr-usb|online=1',
            'power_ref=ucsi-source-psy-pmic_glink.ucsi.01|online=1')
    need([values[k] for k in ('chargerAcOnline','chargerUsbOnline','chargerWirelessOnline')]==list("010"),'online')
    need(values['batteryCapacityLevel']=='UNSUPPORTED' and values['batteryChargeTimeToFullNowSeconds']=='-1','optional fields')
    mv=int(values['batteryVoltage'])
    need(0<int(refs['capacity'])<=100 and 0<int(refs['temp'])<350 and 3000<=mv<5000,'range')
    level,legacy,temp=one(chunk,r'^level: (\d+) voltage: (\d+) temp: (\d+)$')
    exact(chunk,'charge counter: '+refs['charge_counter'],'cycle count: '+refs['cycle_count'],'Full charge: '+refs['charge_full'],
          'status: 5 health: 2 present: 1')
    return dict(capacity=int(refs['capacity']),millivolts=mv,temp_deci_c=int(refs['temp']),fields_equal=12,
                summary_millivolts=int(legacy),summary_agrees=(level,legacy,temp)==(refs['capacity'],str(mv),refs['temp']))

def analyze(log,mode,revision=9,rule=V9):
    data=snapshots(log,mode,revision,rule)
    info=binder(log,mode)
    demand=float(one(log,r'^request=IHealth\|before=absent\|t=([\d.]+)$'))
    first=float(one(log,r'^initial_query=128\|time=([\d.]+)$'))
    need(data['start_ticks']<int(info[0][3])<demand*100<=first*100,'dispatch clock')
    ctl=f" from pid: {info[0][2]} (/system/bin/hwservicemanager)"
    if mode=='stock':
        exact(log,'negative=absent|requests=2|health_services=0')
        need(log.count("Control message: Could not find '"+P21+"' for ctl.interface_start"+ctl)==2,'negative control')
        need(log.count('error code: 0x20')==2 and not any(t in log for t in ('starting service \'health-hal-2-1','getHealthInfo ->','observed_registration=','instance='+SERVICE)),'unexpected service')
        need(re.findall(r'^absent=(\d+)\|',log,re.M)==list('1234'),'negative observation')
        return {**data,'mode':mode,'refused':2}
    exact(log,"<6>init: Control message: Processed ctl.interface_start for '"+P21+"'"+ctl,
        "<6>init: starting service 'health-hal-2-1'...","provider_library=android.hardware.health@2.0-impl-2.1-qti.so|bound=1",
        "android_log=4|HidlServiceManagement|Registered "+P21,
        'positive=health|requests=1|health_services=1|reads=2')
    need(log.count('ctl.interface_start')==1 and log.count('getHealthInfo ->')==2,'query count')
    reg=float(one(log,r'^observed_registration=([\d.]+)\|ticks=\d+$'))
    need(demand-.02<=int(info[1][3])*.01<=first+.05 and first<reg<data['end_s'],'registration timing')
    if mode=='health':
        need(4<reg-demand<8 and log.count('Cannot open battery/capacity')==1 and 'battery_link=1' not in log,'original delay')
    else:
        need(reg-demand<2 and 'Cannot open battery/capacity' not in log and log.count('opened battery/capacity after 0 retries')==1,'fast startup')
        need(('battery_link=1|only=private' in log)==(mode=='named'),'alias scope')
    readings=[];at=reg
    for key,endpoint in [('first',P21),('second',P20)]:
        exact(log,'query='+key+'|exit=0','endpoint='+endpoint+'|rc=0')
        chunk=log.split('sample_at='+key+'|')[1].split('query='+key+'|')[0]
        when=float(one(chunk,r'^t=(\d+[.]\d+)$'))
        need(at<=when<data['end_s'],'sample timing')
        readings.append(readback(chunk))
        at=when
    return {**data,'mode':mode,'registration_observed_s':round(reg-demand,3),'queries':readings}
def match_package(root,s,entries):
    need((root/'envelope.sh').read_text()==s and all((root/k).read_bytes()==b for k,b in entries.items()),'archived runtime')
    need(manifest({k:b for k,b in entries.items() if k!='SHA256SUMS'})==entries['SHA256SUMS'],'input manifest')
def proof(d):
    checked(src/'diagnostic.c','e9f82c364b3bc7c933e2c85a478668dea335e0f1a15d71c70ce6c87d725d5eb7')
    exact((d/'build1/build.log').read_text(),'private_pid_gate=refused|static=1|units=1|size=664392',
          'private_build_cleaned=yes|rc=0','build=single|cpu=0|jobs=1|caps=0|vmem_kib=170000|kmsg=absent','exit=0')
    runs=[];rejected=0
    for n,(build,mode,pin) in PINS.items():
        root=d/f'test{n}'
        s,entries=stage(d,build,mode)
        match_package(root,s,entries)
        need(sha(entries['policy.rpm'])==RPM,'original package')
        log=checked(root/'run.log',pin).decode()
        runs.append(analyze(log,mode))
        for key in ['observer_exit=0','post_data=returned','actual=manager','mount_reentry=verified','selectors=marble:ukee',
                    'owner=501000','private_exit=clean','init_phase=after','status 0 waiting took','policy_unpublished=1',
                    *(['error code: 0x20','absent=4'] if mode=='stock' else ['observed_registration=','reference=temp|','endpoint='+P20,'provider_library=','Processed ctl.interface_start'])]:
            need(key in log,key)
            try:analyze(log.replace(key,'fault',1),mode)
            except (ValueError,IndexError,KeyError):rejected+=1;continue
            raise ValueError('missed corruption '+key)
    need(len({x['run'] for x in runs})==len(runs) and all(x['end_s']<y['start_ticks']*.01 for x,y in zip(runs,runs[1:])),'distinct and serial')
    conflicts=[(r["run"],i,q["millivolts"],q["summary_millivolts"]) for r in runs for i,q in enumerate(r.get("queries",[]),1) if not q["summary_agrees"]]
    need(conflicts==[(runs[0]['run'],2,4373,4374)],'legacy summary divergence')
    current=[]
    for name in ('fresh-20261219-201439.log','trace-20261220-035953.log'):
        data=progress['evaluate']((d/name).read_text(),BOOT,'1417')
        need(not data['ready'] and data['boot_wait']>0 and data['health_wait']>0 and data['pending_jobs']==[2]*4,'production check')
        current.append(data)
    return dict(boot=BOOT,tests=runs,readbacks=sum(len(x.get('queries',[])) for x in runs),invalid_traces_rejected=rejected,
                summary_conflicts=conflicts,production=current,isolated_controls=True,boot_accepted=False,release_ready=False)
if __name__=='__main__':print(json.dumps(proof(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
