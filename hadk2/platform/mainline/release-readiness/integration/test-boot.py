"""Offline negative cases for the read-only activation gate. No fixture
changes are saved, and a fixture success cannot count as a phone result."""
import json,sys,runpy,re
from pathlib import Path
if not __debug__:sys.exit('assertions required')
api=runpy.run_path(str(Path(__file__).with_name('check-boot.py')))
root=Path(sys.argv[1]);src=api['load'](root,'post-')
old='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
test_id='00000000-0000-4000-b000-000000000001'
before=api['evaluate'](src,old)
assert not before['ready'] and before==json.loads((root/'boot-readiness-progress.json').read_text())
assert not before['checks']['android_init'] and before['android']['boot_errors']==15
assert before['android']['pending']==['post_data_returned','no_bootctl_retries','ipa_no_restarts','health_no_waits','firmware_handoff','both_post_data_paths']
original=json.loads((root/'boot-readiness.json').read_text())
assert {k:v for k,v in before['checks'].items() if k!='android_init'}==original['checks']
assert before['retained_gpu_events']==178 and len(before['details'])==1
def edit(inp,key,field,value):
    out=inp.copy();row,n=re.subn('^'+re.escape(field)+'=.*',field+'='+value,inp[key],flags=re.M)
    assert n==1,field
    out[key]=row
    return out
clean={k:v.replace(old,test_id) for k,v in src.items()}
for name,val in [('retained_first','0.0'),('kgsl_ahb_now','0'),('kgsl_ahb','0')]:
    clean=edit(clean,'boot-boundary',name,val)
clean['gpu-events']='\n'.join(l for l in clean['gpu-events'].splitlines() if not l.startswith('['))+'\n'
clean['next-start']=clean['next-start'].replace('|state=pending','|state=active')
for name,val in [('activation_probe','complete|unmet=0'),('psi_monitors','2|state=loaded'),('battery_temperature','i 30'),
                 ('core_temperature','i 38'),('memory','s "normal"')]:
    clean=edit(clean,'next-start',name,val)
clean=edit(clean,'probe-running-camera','camera_runtime','matches')
clean=edit(clean,'probe-running-camera','provider_count','1|isp_count=3|running='+api['extract'](clean['probe-running-camera'],'installed').split('disk=')[1])
assert api['evaluate'](clean,old)['pending']==['android_init']
fixture=re.sub(r'\|state=restarting\|pid=\d+',r'|state=|pid=',clean['android-progress'])
fixture=re.sub(r'^pending=(post-data|bootctl)\|.*\n','',fixture,flags=re.M)
fixture=fixture.replace('marker=present|vendor=absent|system=absent','marker=absent|vendor=1000:1000:700|system=1000:1000:700')
fixture=fixture.replace('children=2|after_post_data=no','children=0|after_post_data=yes')
fixture=fixture.replace('=15|boot_error=15|health_wait=15','=0|boot_error=0|health_wait=0')
clean['android-progress']=fixture
assert api['evaluate'](clean,old)['ready']
assert not api['evaluate'](clean,test_id)['ready']
cases=[('current','system_failed','1'),('current','/sys/fs/ext4/dm-0/errors_count','1'),
       ('current','lipstick','inactive'),('next-start','memory','s "unknown"'),
       ('next-start','psi_monitors','0|state=loaded'),('next-start','battery_temperature','i -9999'),
       ('next-start','battery_temperature','i 66'),('next-start','core_temperature','i -9999'),
       ('next-start','activation_probe','complete|unmet=1'),('boot-boundary','retained_first','8.35'),
       ('boot-boundary','kgsl_ahb_now','1'),('boot-boundary','adc_errors','1'),
       ('boot-boundary','graphics_failure_s','3.5'),('boot-boundary','lit_samples','0'),
       ('boot-boundary','marble-boot-feedback.NRestarts','1'),('boot-boundary','boot_id',old),
       ('probe-running-camera','camera_runtime','activation_pending'),('probe-preserved-audio11','audio11','missing')]
for key,field,bad in cases:
    try:ok=api['evaluate'](edit(clean,key,field,bad),old)['ready']
    except ValueError:ok=False
    assert not ok,(key,field)
for name in clean:
    try:api['evaluate'](dict(clean,**{name:src[name]}),old)
    except ValueError:pass
    else:raise AssertionError('accepted mixed boot '+name)
print('boot_gate=pass|fixture_only=1|positive=1|negative=%d|actual_boot_pass=0'%(len(cases)+len(clean)+1))
