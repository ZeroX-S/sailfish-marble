#!/usr/bin/env python3
"""Require complete, uniquely paired mount, namespace and on-demand IHealth evidence."""
from exercise import *
from combo import RPM,HEADER,with_launch
from publish import NEVRA,DROP,generate,helpers,TEMPLATE
from health_case import EXE
import runpy,json,tempfile
REF=here.parent/'handoff'
sys.path.insert(0,str(REF))
health=runpy.run_path(str(REF/'verify-health.py'))
progress=runpy.run_path(str(here.parent/'progress.py'))
CONFIG='314e6bcf61478884d1c44b986c2a34cb44cb618abb506b1e5cc0b5f241671982'
SCOPE='80bfb042a316740c3b5e15a90812a9991436d1951d4464fb64164b9642d619db'
PINS={
'case2':'3b60ac53d31611baf3975aad0d44579de043e73ed7b759cf12a15a461ae509b9',
'case3':'c812c1517462b593ea98d5dd0ee3147d9a1ef83970df2bea7d71eb273dce7c63',
'client2':'d50296185e6d3e4c58cab246620331747277acd14d63d5e17b72c71405312798',
'client3':'f495bbb30fc3ff524bad8b8f1dcb121b07c807d1717d2be72f74452ab350d9ce',
'combo1':'70aff2e9cea6d2cbfa399bb8b4d394feb93ed7543b0840af4a7001c908375a78',
'combo2':'b4b07adb35ee51cc41e01159a93a3fcd9176cd98310904ff755b090377ff9aa7'}
def one(s,pat):
    found=re.findall(pat,s,re.M)
    need(len(found)==1,pat)
    return found[0]
def exact(s,*what):
    rows=s.splitlines()
    for k in what:need(rows.count(k)==1,k)
def package(d):
    content=generate(d)
    need({k:sha(b) for k,b in content.items()}==json.loads((d/'inputs.json').read_text()),'new source manifest')
    control=checked(d/'build1/build.log','5891250a0e5a15f0ff03a3086e252677decd01ba6490700f2cf7cb1b5e49acfb').decode()
    checked(d/'build1/dispatch',EXE)
    exact(control,'self_test=pass|message=7|declaration=9|process_launch=0','private_pid_gate=refused|static=1|units=1|size=598792',
         'build=single|cpu=0|jobs=1|caps=0|vmem_kib=170000|kmsg=absent','returned=dispatch',
         'input_archive=verified','private_build_cleaned=yes|rc=0','exit=0')
    need(control.splitlines().count(EXE+'  dispatch')==2,'test executable identity')
    checked(here/'dispatch.c','41f4607b1cfd585dc5c2f5e0eddb3cc6e595ae3322090f5503b28a70df3359d3')
    need(sha((here/'dispatch.c').read_bytes())+'  source/dispatch.c' in (d/'build1/inputs.sha256').read_text().splitlines(),'build source')
    oldlauncher=old(d)['parts/usr/libexec/marble-official/start-android']
    with tempfile.TemporaryDirectory() as tmp:
        tmp=Path(tmp)
        trial=tmp/'start-android'
        trial.write_bytes(oldlauncher)
        for options,result in [([],content['launch/selected.sh']),(['-R'],oldlauncher)]:
            subprocess.run(['git','apply',*options],cwd=tmp,input=(here/'0001-prepare-before-lxc.patch').read_bytes(),
                env={'PATH':os.environ['PATH'],'GIT_CEILING_DIRECTORIES':str(tmp.parent)},check=True)
            need(trial.read_bytes()==result,'launcher roundtrip')
    expected={}
    for key,b in content.items():
        if key=='launch.spec':continue
        if key.startswith('launch/'):
            path='/usr/libexec/marble-policy-launch/'+key[7:]
            base='/usr/libexec/marble-policy-launch'
        elif key.startswith('policy/'):
            path='/usr/share/marble-init-policy/'+key[7:]
            base='/usr/share/marble-init-policy'
        else:
            need(key==DROP,key)
            path='/usr/lib/systemd/system/droid-hal-init.service.d/'+DROP
            base=None
        expected[path]=('100755' if key=='launch/select.sh' else '100644',sha(b))
        if base:
            for parent in Path(path).parents:
                if str(parent).startswith(base):expected[str(parent)]=('40755','')
    for i,pin in enumerate(['4d0ba6d59ce3e9bc73033a87659252e3ee2e91d95e10ed255b4a82c86fbf813f','2a09bdb4ee55cb831ec7014f994ca8956ca318d9e2a1dda43467137f01983a42'],1):
        folder=d/f'pack{i}'
        checked(folder/'policy.rpm',RPM)
        s=checked(folder/'build.log',pin).decode()
        exact(s,'boot='+BOOT,'end='+BOOT,'private_build_cleaned=yes|rc=0','exit=0','input_archive=verified','returned=policy.rpm',
              'package='+NEVRA+'|'+HEADER,'policy.rpm: digests OK','scriptlets=0|triggers=0|default_selection=original',
              'scope=packaging|cpu=0|caps=0|jobs=1|compiler=0|vmem_kib=160000',
              *re.findall(r'^Requires: (.+)$',content['launch.spec'].decode(),re.M))
        files=re.findall(r'^file=(\S+?)\|(\d+)\|(\w*)$',s,re.M)
        need(len(expected)==len(files) and {k:(a,b) for k,a,b in files}==expected,'RPM path or mode')
        need('warning:' not in s and 'error:' not in s and s.endswith('exit=0\n'),'packaging exit')
        items,ext,inner=helpers(d)
        pins=checked(folder/'inputs.sha256','c178e7aa4c52d1aea499c4d573724fc307db9bc8ca245f0d18bb0265f96fe755')
        table={n:h for h,n in [r.split() for r in pins.decode().splitlines()]}
        for k,v in content.items():need(checked(folder/k,table['source/'+k])==v,k)
        need(checked(folder/'compile.sh',table['compile.sh'])==(here/'pack.sh').read_bytes(),'recipe')
        need(checked(folder/'inside.sh',table['inside.sh'])==inner.encode() and
             ext.replace('MANIFEST_PIN',sha(pins))==(folder/'invoke.sh').read_text(),'native loader')
    return dict(package=NEVRA,rpm=RPM,header=HEADER,paths=len(expected),files=len(content)-1,
          test_tools_shipped=False,packaging_runs=2,launcher_reversal=True,scriptlets=0,normal_selection='original')
def mounts(s,items,new,enabled):
    run=one(s,r'^run=(mbl-estage\.\w{8})$')
    health['process'](s)
    health['repeated'](s,CONFIG+'  /run/marble-halium/android.conf',TEMPLATE+'  /usr/libexec/marble-official/start-android')
    payload=NEVRA+'|'+HEADER if new else 'adaptation-marble-init-policy-0.1-1.hadk2.7.aarch64|1831dc48ca31ec7659437da035d83155692494d1'
    exact(s,'SHA256SUMS: OK','policy.rpm: digests OK','payload='+payload,'isolation=cpu0|nice=19|net=lo|tmpfs_mib=24',
       'configuration=byte-identical|phase=after-graphics-sensors-codec-binder|board=board',
       'stage=prepared|inputs=217|files=41|config=separate|activation=0',
       'synthesized=b785532a802de89a701ed7705b69c188c4d7ca194dbae9cc97ff68fc547f7f9e|entries=41|roles=host-verified',
       'parser=STOPPED|executed=0','/usr/bin/lxc-start: OK','/usr/lib64/liblxc.so.1: OK',
       'lxc_before=STOPPED|name=marble-view-'+run.split('.')[1]+'|scope_entries=41|isolated=1',
       'nested_before=25','nested_after=25','lxc_exit=0','probe=started|pid=1','probe=finished',
       'manifest='+SCOPE,'state_after=STOPPED','groups_clean=1','cleanup=0|activated=0|host_config_changed=0','phone_exit=0')
    need(s.endswith('phone_exit=0\n') and not re.search(r'^(?:error|invalid_step|policy_error|stage_refused|failed|warning:)',s,re.M|re.I),'complete')
    pairs=re.findall(r'^source=(\d+)\|file=(\S+?)\|device_inode=(\d+:\d+)$',s,re.M)
    seen=re.findall(r'^seen=(\d+)\|file=(\S+?)\|state=ro\|owner=([:0-9]+)\|device_inode=(\d+:\d+)$',s,re.M)
    need([p for _,p,i in pairs]==items and [int(n) for n,p,i in pairs]==list(range(1,42)),'sequence')
    need(len({i for _,p,i in pairs})==len(pairs)==41 and [(n,p,i) for n,p,a,i in seen]==pairs,'coverage')
    need(all(a==('0:2000:755' if p=='system/bin/on-post-data.sh' else '0:0:644') for n,p,a,i in seen),'modes')
    for k in ['mnt','pid','ipc','uts','net']:
        v=[one(s,rf'^{role}_ns={k}\|{k}:\[(\d+)\]$') for role in ('parent','guest')]
        need(v[0]!=v[1],k)
    if enabled:
        exact(s,'bounds=private|caps=0|nnp=1|network=lo|guest_sdk=32|android_init=not-started',
             'effective=verified|files=41|boot_service=0|bootctl_request=0|ipa_auto=0|health_interfaces=2|donor_init_commands=0',
             'lxc_after=STOPPED|originals=217|temporary_groups=0|donor_init_commands=0',
             'boundary=verified|files=217|hardware=unchanged|real_binder_opened=0|android_init=0')
    else:
        exact(s,'bounds=private|caps=0|nnp=1|devices=0|network=lo|android_init=absent',
             'effective=verified|files=41|boot_service=0|bootctl_request=0|ipa_auto=0|health_interfaces=2|commands_executed=0',
             'lxc_after=STOPPED|originals=217|temporary_groups=0|android_commands=0',
             'boundary=verified|files=217|hardware=unchanged|binder_opened=0|android_init=0')
    if new:
        exact(s,'selector=pass|defaults=3|explicit=1|rejected=6','copy_prepared=1|output_mode=700|base_mode=755',
              'policy_published=1|inputs=217|mounts=41|owner=0:0:700|base_unchanged=1','lxc_source=published|prefix=isolated|entries=41',
              'policy_unpublished=1|owned=42','stage_isolated=1|host_mode=755|copy_mode=755')
        need(re.findall(r'^prepare_rejected=(.+)$',s,re.M)==['stage-owner','binder','count','occupied','changed'],'admission')
    else:exact(s,'stage=reverted|files=41|base_unchanged=1','stage_isolated=1|host_mode=755|copy_mode=700')
    return run
def services(s):
    def identities(tag):
        rows=re.findall(r'^'+tag+r'=(\w+)\|id=([a-f0-9]+:[a-f0-9]+)\|mount=(\d+)\|ino=(\d+)$',s,re.M)
        need([p[0] for p in rows]==['binder','hwbinder','vndbinder'] and len({p[2] for p in rows})==1,'bus identifiers')
        return rows
    public=identities('public_node')
    p=identities('private_node')
    need(public==identities('public_after') and p==identities('guest_node'),'node references')
    need(public==[(k,'1f9:'+str(i),'46',str(i+3)) for i,k in enumerate(('binder','hwbinder','vndbinder'),1)],'stable bus')
    need(len({i[1] for i in p+public})==6 and p[0][2]!=public[0][2],'private Binder')
    need(s.count('read_only=')==10 and s.count('power_input=')==4,'read-only views')
    exact(s,'health_inputs=ready|uid=1000|private_binder=3|shared_control=0','/bin/dispatch: OK',
       'control_done=1|launched=1|requests=1|denied=1|property_writes=0',
       'health_endpoint=verified|production_init=0|ipa_started=0|boot_started=0','guest_health_exit=0',
       'android_sdk=32|uid=1000|controlled_device_paths=0','query=first|exit=0','query=second|exit=0',
       'vendor/etc/init/vendor.sensors.sscrpcd.rc: OK','vendor/etc/init/android.hardware.health@2.1-service.rc: OK',
       'system/bin/hwservicemanager: OK','system/bin/lshal: OK','vendor/bin/hw/android.hardware.health@2.1-service: OK',
       'vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so: OK')
    processes=re.findall(r'^actor=(\S+)\|pid=(\d+)\|start=(\d+)\|uid=1000\|caps=0\|nnp=1$',s,re.M)
    need(len(processes)==5 and processes[1:3]==processes[3:],'same service')
    need([r[0] for r in processes[:3]]==['/bin/dispatch',health['MANAGER'],health['SERVICE']],'actors')
    broker,manager,svc=processes[:3]
    need(len({r[1] for r in processes})==3 and int(svc[2])>int(manager[2])>=int(broker[2]),'dispatch order')
    exact(s,'control=private|eligible=1|manager='+manager[1]+'|uid=1000',
        'dispatch=health|requested='+health['IFACE']+'|manager='+manager[1]+'|health='+svc[1]+'|from=android',
        'bound='+svc[1]+'|hwbinder='+p[1][1],'bound='+manager[1]+'|hwbinder='+p[1][1])
    t0=float(one(s,r'^service_before=absent\|at=(\d+[.]\d+)$'))
    t1=float(one(s,r'^demand=observed\|first=128\|initial_return=(\d+[.]\d+)$'))
    t2=float(one(s,r'^spawned_at=(\d+[.]\d+)\|pid='+svc[1]+r'$'))
    need(int(manager[2])*.01<t0<=t1<=t2 and t0-.01<=int(svc[2])*.01<=t2+.01,'request then start')
    scans=re.findall(r'^scan=(\w+)\|t=(\d+[.]\d+)\|interfaces=(\d+)\|rc=(\d+)$',s,re.M)
    need([n for n,t,c,r in scans]==['1','2','3','4','5','6','final'],'query order')
    need([c for n,t,c,r in scans]==list('0000022') and set(r for n,t,c,r in scans)=={'72'},'registration and enumeration')
    moments=[float(t) for n,t,c,r in scans]
    need(t2<moments[0] and moments==sorted(set(moments)) and 4<moments[5]-t2<7,'registration time')
    records=[]
    for i,tag in enumerate(('first','second')):
        segment=s.split('sample_at='+tag+'|')[1].split('query='+tag+'|')[0]
        need(float(one(segment,r'^t=(\d+[.]\d+)$'))>=moments[i+5],'sample timing')
        records.append(health['sample'](segment))
    return {'manager_start':int(manager[2]),'service_start':int(svc[2]),'pid':int(svc[1]),'private_hwbinder':p[1][1],
            'first_reply':128,'list_rc':72,'observed_registration_s':round(moments[5]-t0,2),'queries':records}
def result(d):
    pkg=package(d)
    first=checked(d/'case1/run.log','b0f6af23b1cfda1ce544b61801f75a15aa452e8b4815fa2c7722460f89df9757')
    need(b'cleanup=1' in first and first.endswith(b'phone_exit=1\n'),'failed pilot')
    bind=checked(d/'client1/run.log','cd0c2523b337f068bd3837a4329a0b2ce6278d541515fa85addb498054a03752')
    need(b"can't stat '/dev/binder'" in bind and bind.endswith(b'phone_exit=1\n'),'failed binder view')
    raw=checked(d/'progress-20261219-125104.log','232b4037f36de2fb540ce8f4b34e5ffeba4217a1bee9e40a55dd67c9486fd6a1').decode()
    baseline=progress['evaluate'](raw,BOOT,'1417')
    need(not baseline['ready'] and baseline['markers_present']==4 and baseline['pending_jobs']==[2]*4,'production boundary')
    refs=checked(d/'pack1/policy/candidate.sha256',SCOPE)
    items=[r.split()[1] for r in refs.decode().splitlines()]
    runs=[];trials=[];controls=0
    for tag,pin in PINS.items():
        stage=d/tag
        new=tag.startswith('combo')
        enabled=not tag.startswith('case')
        text=checked(stage/'run.log',pin).decode()
        program,inputs=with_launch(d,tag[-1]) if new else script(d,enabled)
        need(program==(stage/'envelope.sh').read_text(),'launcher')
        for name,blob in inputs.items():need((stage/name).read_bytes()==blob,(tag,name))
        runs.append(mounts(text,items,new,enabled))
        if enabled:trials.append(services(text))
        probes=['probe=started','lxc_exit=0','owner=0:2000:755','source=41','seen=29','guest_ns=mnt','parent_ns=uts','nested_after=',
                'cleanup=0','uid=1000|caps=0' if enabled else 'devices=0','effective=verified','groups_clean=1','probe=finished','phone_exit=0']
        if enabled:probes+=['launched=1','property_writes=0','first=128','|manager=','bound=','guest_node=hwbinder',
                'public_after=vndbinder','query=second','getHealthInfo','reference=voltage_now','read_only=system','scan=6','sample_at=first']
        if new:probes+=['selector=pass','policy_published=','lxc_source=published','prepare_rejected=changed','policy_unpublished=']
        for p in probes:
            need(p in text,p)
            mutated=text.replace(p,'[absent]',1)
            try:
                mounts(mutated,items,new,enabled)
                if enabled:services(mutated)
            except (ValueError,IndexError,KeyError):controls+=1
            else:raise ValueError('accepted incomplete evidence: '+p)
    need(len(runs)==len(set(runs))==6 and len({r['service_start'] for r in trials})==4,'independent runs')
    return dict(boot=BOOT,production=baseline,**pkg,lxc_runs=len(runs),mounts_per_run=len(items),mount_observations=len(runs)*len(items),
                power_queries=sum(len(t['queries']) for t in trials),tests=trials,negative_receipts=controls,excluded_attempts=2,
                private_dispatch=True,real_android_init=False,full_configuration_started=False,live_switched=False,
                health_auto_via_android_init=False,release_accepted=False)
if __name__=='__main__':print(json.dumps(result(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
