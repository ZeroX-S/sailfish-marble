#!/usr/bin/env python3
"""Two fresh, non-overlapping passive samples. Synthetic successes stay in memory."""
from receipts import *
import runpy
CS=HERE.parent
TRACK=[('android-init-progress1-20261219-093000.log','7009f9661364f646c217d52824bf6c235e754b1f38577394717746341894e76e'),
       ('android-init-progress2-20261219-093119.log','7103ba697a0644723218c95e58b0aae7cb92aca7399fd171a07321e0435e000d')]
PENDING=['post_data_returned','no_bootctl_retries','ipa_no_restarts','health_no_waits','firmware_handoff','both_post_data_paths']
def run(d):
    checked(CS/'boot-health.sh','ba98d4144fe41183e47685c01cc41f3f4cd9452febf621621206676d28d0a397')
    prior=checked(d/'boot/prior-boot-health.sh','f7c0517d5ebc5c2a2507b32131f8b3b546f228435a8b0d47e94914e816446d59')
    need(b'ps -A -o NAME' in prior,'old capture')
    first=checked(d/'android-marker-20261219-092845.log','7155208dac5d39564ea74a16bb6e68aea4b431980785c823af26ccc5cf225a58').decode()
    need(len(re.findall(r'^job= +90 +1 +sh +sh$',first,re.M))==2,'script name')
    for line in ['proc=90|comm=on-post-data.sh|exe=/system/bin/sh|parent_start=1:1540',
        'proc=114|comm=bootctl|exe=/system/bin/bootctl|parent_start=90:1561',
        'exists=/dev/.booting|type=regular empty file|0:0:0:0','missing=/data/vendor_de/0/fpdata',
        'missing=/data/system/users/0/fpdata','mount=/data|type=tmpfs|id=965','mount=/dev|type=tmpfs|id=995']:
        need(first.splitlines().count(line)==2,line)
    e=d.parent/'integration-20261219'
    api=runpy.run_path(str(CS.parent/'check-boot.py'))
    progress=runpy.run_path(str(CS/'progress.py'))
    def assess(s):return progress['evaluate'](s,BOOT,'1417')
    reports=[];last=0;all_pids=set()
    for idx,(name,pin) in enumerate(TRACK):
        s=checked(d/'boot'/name,pin).decode()
        if not idx:need(s==(e/'post-android-progress.log').read_text(),'gate sample')
        start,end=(int(single(s,r'^'+k+r'_epoch=(\d+)$')) for k in ['from','until'])
        need(last<start<end,'time order')
        last=end
        state=assess(s)
        need(state['pending']==PENDING and not state['ready'] and state['pending_jobs']==[2]*4,'pending children')
        need(state['post_data_chains']==[[[90,1540,114,1561]]]*4,'parent chain')
        need(state['markers_present']==4 and state['init_start_ticks']==1426,'marker and start tick')
        need(state['boot_errors']==state['boot_wait']==state['health_wait']==15-idx,'wait series')
        pids=re.findall(r'^unit=vendor\.(?:boot-hal-1-2|ipacm)\|state=restarting\|pid=(\d+)$',s,re.M)
        need(len(pids)==len(set(pids))==8 and not all_pids.intersection(pids),'provider restart series')
        all_pids.update(pids)
        need(s.count('|complete=1|manager=running|logging=running')==4,'host vs Android')
        need(s.count('roots=995:965|marker=present|vendor=absent|system=absent|apex=ready')==4,'post conditions')
        reports.append({k:state[k] for k in ['window_s','boot_errors','health_wait','boot_wait','markers_present']})
    records=api['load'](e,'post-')
    report=api['evaluate'](records,BOOT)
    need(not report['ready'] and report==json.loads((e/'boot-readiness-progress.json').read_text()),'combined boot gate')
    need(not report['checks']['new_boot_id'] and not report['checks']['android_init'],'existing boot only')
    need(report['android']['pending']==PENDING,'combined failure reasons')
    sample=records['android-progress']
    clean=re.sub(r'\|state=restarting\|pid=\d+',r'|state=|pid=',sample)
    clean=re.sub(r'^pending=.*\n','',clean,flags=re.M).replace('children=2|after_post_data=no','children=0|after_post_data=yes')
    clean=clean.replace('=15|boot_error=15|health_wait=15','=0|boot_error=0|health_wait=0')
    clean=clean.replace('marker=present|vendor=absent|system=absent','marker=absent|vendor=1000:1000:700|system=1000:1000:700')
    need(assess(clean)['ready'],'synthetic control')
    def reject(s,reason):
        try:out=assess(s)
        except ValueError:return
        need(not out['ready'],'false positive '+reason)
    prior=(e/'post-android-health.log').read_text()
    reject(prior,'prior capture')
    invalid=[
        ('init_start=1426','init_start=1522'),('roots=995:965','roots=995:995'),('roots=995:965','roots=995:967'),
        ('marker=absent','marker=present'),('vendor=1000:1000:700','vendor=1000:1000:755'),
        ('system=1000:1000:700','system=absent'),('system=1000:1000:700','system=0:1000:700'),
        ('apex=ready','apex=starting'),('children=0','children=1'),('after_post_data=yes','after_post_data=no'),
        ('pid=26|job','pid=0|job'),('pid=30|job','pid=26|job'),('pid=33|job','pid=35|job'),
        ('job=1:1483:S','job=1:1483:Z'),('job=1:1483:S','job=1:1487:S'),('job=1:1483:S','job=2:1483:S'),
        ('job=1:1485:S','job=1:1425:S'),('core=servicemanager','core=hwservicemanager'),
        ('core=vndservicemanager','wrong=vndservicemanager'),('state=running','state=stopped'),
        ('unit=health-hal-2-1|state=|pid=','unit=health-hal-2-1|state=running|pid=0'),
        ('unit=vendor.ipacm|state=|pid=','unit=vendor.ipacm|state=running|pid=30'),
        ('unit=vendor.audio-hal|state=|pid=','unit=vendor.audio-hal|state=|pid=23'),
        ('init_start=1426','pending=post-data|pid=90|parent_start=1:1540\ninit_start=1426'),
        ('init_start=1426','pending=bootctl|pid=114|parent_start=90:1561\ninit_start=1426'),
        ('core=logd','pending=post-data|pid=90|parent_start=1:1540\ncore=logd')]
    for token,bad in invalid:
        need(token in clean,token)
        reject(clean.replace(token,bad,1),token)
    # Demonstrate that the previous test cannot decide these cases. Removing
    # the extra evidence would turn this exact negative into a false pass.
    blind=clean.replace('marker=absent','marker=present').replace('system=1000:1000:700','system=absent')
    legacy_text=re.sub(r'^(?:core|init_start)=.*\n','',blind,flags=re.M)
    need(progress['legacy']['evaluate'](legacy_text,BOOT,'1417')['ready'],'previous sensitivity')
    reject(blind,'fixture missing both handoffs')
    reject(legacy_text,'v1 fixture')
    return dict(boot=BOOT,observations=reports,post_data_pid=90,bootctl_pid=114,
        stable_core_processes=4,unique_restarting_service_pids=len(all_pids),
        total_waits_per_interface=sum(row['health_wait'] for row in reports),
        ordinary_gate_ready=False,android_ready=False,pending=PENDING,
        negative_cases=len(invalid)+3,positive_fixture_only=True,existing_host_inputs=6,new_android_inputs=1)
if __name__=='__main__': print(json.dumps(run(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
