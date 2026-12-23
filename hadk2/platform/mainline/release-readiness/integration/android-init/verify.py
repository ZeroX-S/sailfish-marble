#!/usr/bin/env python3
"""Offline validation of the Android init diagnosis and the private bind trial."""
from pathlib import Path
from analyze import catalog,exact
from plan import BOOT,SELECT,START,POST,IPA,DEDICATED,BASE,PREFIX,CONF,CODEC,sha,need,old,validate,render
from trial import build
import re,sys,json,statistics

def one(s,p):
    found=re.findall(p,s,re.M)
    need(len(found)==1,p)
    return found[0]
def blocked_post(data):
    exact(data,'boot='+BOOT+'|init=1445','end='+BOOT+'|init=1445',
          'private_scratch=absent',BASE+'  '+CONF,PREFIX+'  /usr/share/marble-halium/android.conf',
          'boot_state=restarting|ipa_state=restarting|health_state=',
          'client=90|exe=/system/bin/sh|parent=1|start=1540',
          'client=114|exe=/system/bin/bootctl|parent=90|start=1561',
          'client=7579|exe=/vendor/bin/hw/android.hardware.gnss-aidl-service-qti|parent=0|start=4243',
          'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    need(len(set(re.findall(r'^([\w.-]+\.ko): OK$',data,re.M)))==6,'audio')
    entries=re.findall(r'^entry=(\w+)\|(\d+\.\d+)\|(\d+)$',data,re.M)
    def find(label,expect):
        out=[(round(1000*float(t)),int(p)) for l,t,p in entries if l==label]
        need(len(out)==expect,label)
        return out
    fs=find('no_fstab',12)
    need(len(set(p for t,p in fs))==12,'unique HAL processes')
    for label in ['merge','boot_failure','hal_exit']:
        rows=find(label,13)[1:]
        need(all(b==y and 0<=x-a<=10 for (a,b),(x,y) in zip(fs,rows)),label+' same pid')
    delays={}
    for label,pid in [('boot_wait',114),('boot_request',33),('health_wait',7579),('health_request',33),('health_failure',33)]:
        events=find(label,13 if label=='health_failure' else 12)[-12:]
        need(all(q==pid and abs(a-t)<100 for (t,q),(a,_) in zip(events,fs)),label+' owner')
        gaps=[b[0]-a[0] for a,b in zip(events,events[1:])]
        need(len(gaps)==11 and min(gaps)>850 and max(gaps)<1150,'interval')
        delays[label]=statistics.median(gaps)
    need(abs(fs[-1][0]-1000*float(one(data,r'^now=([\d.]+)$')))<1000,'log age')
    return dict(events=len(fs),worker_pids=[p for t,p in fs],interval_ms=delays,window_ms=fs[-1][0]-fs[0][0],
                boot_client='bootctl',health_client='gnss-aidl-service-qti',activation_changed=False)
def check_before(d):
    first=(d/'loop-check-20261219-081830.log').read_text()
    need(first.splitlines().count('boot='+BOOT+'|init=1445|start=1426')==2,'init identity')
    exact(first,'probe=complete|android_control_calls=0')
    versions=re.findall(r'^sample=(\d+)\|uptime=([\d.]+)\|status=restarting\|pid=(\d+)\|health=$',first,re.M)
    need([i for i,t,p in versions]==list('1234') and len({p for i,t,p in versions})==4,'four changing PIDs')
    pids=re.findall(r'^\s*[\d.]+\s+(\d+) \d+ I android.hardware.boot@1.2-service: .*failed to find device default fstab$',first,re.M)
    reset=re.findall(r'^\s*[\d.]+\s+(\d+) \d+ E android.hardware.boot@1.2-service: Could not read merge status: failed to read default fstab$',first,re.M)
    need(len(set(reset)&set(pids))>=11,'before fstab')
    ctx=(d/'init-context-20261219-081940.log').read_text()
    exact(ctx,'boot='+BOOT+'|init=1445','end='+BOOT+'|init=1445','runtime_prefix=match','property=ro.hardware|unknown',
        'property=ro.boot.fstab_suffix|','property=ro.boot.hardware|','property=ro.boot.hardware.platform|','property=ro.boot.slot_suffix|',
        'property=sys.boot_completed|1','property=init.svc.vendor.boot-hal-1-2|restarting','path=/dev/block/by-name|exists=0')
    origin=(d/'init-lifecycle-20261219-082034.log').read_text()
    exact(origin,'boot='+BOOT+'|init=1445','end='+BOOT+'|init=1445',
          'process=114|name=bootctl|parent=90|start=1561','process=90|name=on-post-data.sh|parent=1|start=1540',
          '/system/bin/bootctl','bootctl','mark-boot-successful','    exec - root -- /system/bin/on-post-data.sh')
    need('    bootctl mark-boot-successful\nfi\n---' in origin,'tail')
    support=(d/'init-support-20261219-082528.log').read_text()
    exact(support,'missing=/dev/ipa','present=/sys/class/net/rmnet_ipa0','ipa_driver=1','exec_exists=/vendor/bin/ipacm',
          'property=init.svc.vendor.audio-hal|','property=init.svc.gnss_service|','property=init.svc.vendor.camera-provider-2-7|',
          'property=init.svc.vendor.sensors-hal-2-1-multihal|')
    pair=re.findall(r'^sample=[12]\|t=[\d.]+\|ipa=restarting\|ipa_pid=(\d+)\|slot=restarting\|slot_pid=(\d+)$',support,re.M)
    need(len(pair)==2 and pair[0][0]!=pair[1][0] and pair[0][1]!=pair[1][1],'restarting pair')
    details=(d/'init-following-20261219-082054.log').read_text()
    exact(details,'missing=/data/vendor_de/0/fpdata','exists=/data/phh/empty_dir','missing=/dev/kmsg','missing=/dev/block/by-name/misc')
    need('<name>android.hardware.boot</name>' in details,'manifest')
    earlier=(d/'init-waits-20261219-081957.log').read_text()
    for msg in ['Waited one second for android.hardware.boot@1.0::IBootControl/default','Could not initialize BootControl module',
                'Trying again for android.hardware.health@2.1::IHealth/default','Could not get passthrough implementation for android.hardware.boot@1.0::IBootControl/default.']:
        need(msg in earlier,msg)
    own=(d/'init-services-20261219-082335.log').read_text()
    for name in ('android.hardware.sensors@2.1-service.multihal','vendor.qti.camera.provider@2.7-service_64','android.hardware.gnss-aidl-service-qti'):
        one(own,r'^\s*\d+\s+0 '+re.escape(name)+'$')
    for service in ('sensor-hal','camera','audio-prepare','modem'):
        one(own,r'^unit=marble-halium-'+service+r'\|MainPID=\d+\|Result=success\|NRestarts=0\|ActiveState=active\|SubState=(running|exited)\|$')
    return len(set(pids))
def check_binding(s):
    run=one(s,r'^run=(mbl-init-trial[.]\w+)$')
    for x in ('boot='+BOOT+'|init=1445',BASE+'  '+CONF,PREFIX+'  /usr/share/marble-halium/android.conf',
              'audio11=unchanged|pulse=14539|lipstick=14607|mce=335|sensorfwd=7872','failed=0'):
        need(s.splitlines().count(x)==2,x)
    for unit,pid in [('droid-hal-init',1417),('marble-halium-modem',1659),('marble-official-gnss',12840),('marble-halium-camera',8789),
                     ('marble-halium-sensor-hal',2806),('marble-halium-audio-prepare',0)]:
        need(s.splitlines().count('owner='+unit+'|MainPID='+str(pid)+'|NRestarts=0|ActiveState=active|')==2,unit)
    for name in SELECT:need(s.splitlines().count(name+': OK')==4,name)
    exact(s,'parsed=baseline.conf|container=STOPPED','parsed=candidate.conf|container=STOPPED','invalid_config=refused',
        'view=verified|files=7|read_only=7|class_holds=5|automatic_slot_commands=0','image_drift=refused',
        'end=private-files-restored|stopped_instance=1|active_config_unchanged=1|launches=0','cleanup=0|active_namespace=unchanged')
    need(re.findall(r'^restored_after=(\d+)\|content=original\|mounts=0$',s,re.M)==list('1234567'),'rollback points')
    need(s.splitlines()[-1].startswith('phone_probe_exit=0|log='),'phone wrapper')
    return run
def verify(d):
    files,config=old(d)
    raw,script=build(d)
    need(raw==(d/'trial2.tar').read_bytes() and sha(raw)=='a6c9e6637da6df3b6643bdf2ea8b18e6b15bea9f278d245d07a80f9ceff314c2' and
         script==(d/'trial2.sh').read_text(),'test inputs')
    first=check_before(d)
    post=(d/'init-post-20261219-082903.log').read_text()
    state=blocked_post(post)
    tests=[]
    for n in (1,2):
        file,=d.glob('init-bind'+str(n)+'-*.log')
        text=file.read_text()
        need(text.endswith('phone_probe_exit=0|log='+file.name+'\n'),'id')
        tests.append(check_binding(text))
    need(len(set(tests))==2,'unique trials')
    desc=catalog(d)
    need(desc==json.loads((d/'catalog.json').read_text()),'class map')
    bad=0
    for fn,src,targets in [(check_binding,text,['owner=droid-hal-init','NRestarts=0','cleanup=0','active_config_unchanged=1','content=original',
        'restored_after=2','restored_after=7','image_drift=refused','read_only=7','class_holds=5','phone_probe_exit=0',
        'parsed=baseline.conf','parsed=candidate.conf','invalid_config=refused','launches=0','failed=0',*[k+': OK' for k in SELECT]]),
        (blocked_post,post,['private_scratch=absent','boot_state=restarting','audio11=preserved','parent=90','entry=boot_wait',
          'entry=health_request','entry=no_fstab','entry=hal_exit','entry=boot_request','entry=health_failure','entry=merge'])]:
        for t in targets:
            need(t in src,t)
            try:fn(src.replace(t,'ABSENT',1))
            except ValueError:bad+=1
            else:raise ValueError(t)
    for target in SELECT:
        value=render(files)
        value[target]=files[target]
        try:validate(files,config,value)
        except ValueError:bad+=1
        else:raise ValueError('unmodified file accepted '+target)
    return dict(boot=BOOT,android_pid=1445,before_distinct_boot_pids=first,after=state,active_ipa_restarting=True,
        post_data_wait=True,private_mount_trials=tests,points_per_trial=7,negative_cases=bad,invalid_config_rejected=True,
        boot_or_slot_changes=False,script_executed=False,changed_running_container=False,framework_boot_verified=False,
        production_rollback_verified=False,owner_duplicates_guarded=len(DEDICATED),class_counts={k:x['remaining'] for k,x in desc['groups'].items()},
        automatic_boot_approved=False,audio_candidate=11,health_lookup_unresolved=True,gnss_fix_tested=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
