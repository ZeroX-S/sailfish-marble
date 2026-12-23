"""Verify the observed 7.2.8 start without changing or relabeling the prior one."""
from pathlib import Path
import hashlib,json,re,runpy,sys
HERE=Path(__file__).resolve().parent
OLD='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
BOOT='361a4524-f25c-4ebe-bd66-08807873c80c'
RPM='3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e'
MODULES='35c3960da6e1d6654d2941057b7691299f126a4f879466fc73f5cad3301f61ed'
CHECKS=runpy.run_path(str(HERE.parent/'check-boot.py'))
def need(ok,key):
    if not ok:raise ValueError(str(key))
def digest(f):
    need(f.is_file() and not f.is_symlink(),'regular input '+f.name)
    return hashlib.sha256(f.read_bytes()).hexdigest()
def one(text,pattern):
    rows=re.findall('^'+pattern+'$',text,re.M)
    need(len(rows)==1,pattern)
    return rows[0]
def module_tests(inputs):
    # Exercise both the historical pathless form and multi-module records.
    modules=CHECKS['module_set']
    state=inputs['current']
    activation=inputs['next-start']
    records=[r for r in activation.splitlines() if r.startswith('module=')]
    need(len(records)==6 and modules(state,activation),'loaded set')
    n=0
    for row in records:
        for damaged in ('',row+'\n'+row,row.replace('active','pending'),row.split('|path=')[0],
                        row+'.other',row.replace('pid=','pid=0')):
            need(not modules(state,activation.replace(row+'\n',damaged+'\n')),'rejected module')
            n+=1
        if not row.startswith('module=dsme-'):
            need(not modules(state,activation.replace(row,re.sub(r'pid=\d+','pid=777777',row))),'wrong process')
            n+=1
    return n
def verify(d):
    samples=runpy.run_path(str(HERE/'observe.py'))['samples']
    listing=(d/'collection.tsv').read_text().splitlines()
    need(len(listing)==len(samples)==9,'nine checks')
    for line,(name,src) in zip(listing,samples):
        need(line.split('\t')==[name,digest(src),'0',digest(d/('post-'+name+'.log'))],name)
    src=CHECKS['load'](d,'post-')
    baseline=CHECKS['evaluate'](src,OLD)
    need(baseline==json.loads((d/'readiness.json').read_text()),'original input')
    need(baseline['boot']==BOOT and baseline['previous']==OLD and not baseline['ready']
         and baseline['pending']==['early_log_present','no_kgsl_ahb','android_init']
         and sum(baseline['checks'].values())==14 and len(baseline['checks'])==17,'start status')
    def log(key):
        text=(d/(key+'.log')).read_text()
        need(BOOT in text,'boot match '+key)
        return text
    first=log('first')
    prior=(d.parent/'android-init-20261219/recovery/after.log').read_text()
    need('retained_boot=-1|id='+OLD.replace('-','') in first and 'retained_boot=0|id='+BOOT.replace('-','') in first,'boot provenance')
    need('boot='+OLD in prior and 'headers=800|digest='+RPM in prior and 'rpm_count=800|header_digest='+RPM in first,'headers')
    need('module_set='+MODULES+'|loaded=138' in prior and 'modules=138|set='+MODULES in first,'module set')
    need('temporary=0|end='+BOOT in first and 'pstore_count=0|saved=0' in first,'first')
    early=src['boot-boundary']
    get=CHECKS['extract']
    scan=log('scanout')
    need('marble_boot_feedback=handoff|wayland_socket=present|display_service=active|foreign_framebuffer='
         +get(early,'handoff_framebuffer')+'|own_framebuffer_absent=1|crtc_active=1|framebuffer_writes_stopped=1' in scan,'frame transfer')
    need('marble_boot_feedback=stopped|display_resource_released=1|services_changed=0' in scan and
         'get_tklock_mode=s "locked"' in scan and 'get_display_status=s "off"' in scan
         and 'output=/sys/class/drm/card1-DSI-1/modes|1080x2400' in scan and
         'lipstick=14335|start=4351|wayland=socket' in scan and 'ram_kb=11241232' in scan and
         'failed=0|panel=4|end='+BOOT in scan,'locked display')
    need(baseline['retained_gpu_events']==int(get(early,'kgsl_ahb'))==int(get(early,'kgsl_ahb_now'))==int(get(scan,'ahb'))==31
         and baseline['details']==[dict(register0='0x10008e07',register1='0x12144',events=31)],'AHB evidence')
    android=baseline['android']
    need(android['pending']==['post_data_returned','no_bootctl_retries','ipa_no_restarts','health_no_waits','firmware_handoff','both_post_data_paths']
        and android['boot_errors']==android['boot_wait']==android['health_wait']==15 and android['init_pid']==1480
        and android['post_data_chains']==[[[90,1504,114,1522]]]*4,'post-data')
    watches=log('post-watch')
    watch=re.findall(r'^role=(\w+)\|pid=\d+\|ticks=\d+\|service=active\|restarts=0\|override_loaded=1\|actual=watcher\|pidfds=(\d+)$',watches,re.M)
    need(len(watch)==5 and dict(watch)==dict(modem='9',camera='2',vibrator='1',ims='3',gnss='2') and
         'service_watches=5|pending=0|failures=0|temporary=0|panel=4|suspend=0' in watches,'watchers')
    ims=log('ims')
    need('running=event' in ims and 'MainPID=13355\nNRestarts=0' in ims and
         'target_route_count=1\ntarget_rule_count=1' in ims and 'media_alias=canonical|pending=0' in ims,'IMS event reader')
    activation=src['next-start']
    negative=module_tests(src)
    need('module=dsme-server|state=active|pid=396|path=/usr/lib64/dsme/marble-thermal.so' in activation and
         'pid=dsme-server|value=396|start=302' in first and 'light_policy=active' in activation,'thermal owner')
    monitor=log('post-display')
    need('memory=s "normal"|watchers=2' in monitor and 'unmet=0|end='+BOOT in monitor,'memory state')
    for piece in ('policy','display','memory'):need('piece='+piece+'|state=active' in monitor,piece)
    maps=log('mapped1')
    need('old_graphics=0' in maps and 'failed_system=0|failed_user=1' in maps and
         'mce_memory_config=adaptation-marble-mce-memory-0.1-2.aarch64' in maps and
         'ExecMainStatus=1\nActiveState=failed' in maps,'mappings')
    for name,pin in [('libhybris-platformcommon.so.1.0.0','15d14f2d20787b610509ed1fa8220021bc0c02b8af008061e6024313ae5a323b'),
                     ('qt5/plugins/sensors/libqtsensors_sensorfw.so','d9c3e8dcb7d1f349f2c22d2f20492fbf0004a068f32085afb563b4fcadbf30ee')]:
        one(maps,'mapped=/usr/lib64/'+re.escape(name)+r'\|inode=[1-9][0-9]*\|hash='+pin)
    account=log('session')
    need('records=2|qmf=2|empty=1|errors=0' in account and 'Requires=messageserver5-accounts-check.service' in account
        and '14cb5fd465b0d9ea78a410492cdb3d3b70734b599588d5b76a25730cf7387381  /usr/bin/qmf-accountscheck' in account,'account decision')
    trend=log('trend1')
    need('mce_lines=31|backlight_errors=0|critical=0' in trend and 'root=/dev/mapper/sailfish-root|home=/dev/mapper/sailfish-home|end='+BOOT in trend,'temperature scope')
    points=re.findall(r'^sample=(\d+)\|time=([.0-9]+)\|battery_raw=(\d+)\|mce=311\|dsme=396\|panel=4\n'
          r'battery_temperature=i (\d+)\ncore_temperature=i (\d+)\nestimate_surface_temperature=i -9999\n'
          r'cpu_zones=(\d+)\|peak_mc=(\d+)\nmemory=s "normal"\|psi=total=0\|oom=0$',trend,re.M)
    need([x[0] for x in points]==list('1234') and all(float(q[1])-float(p[1])>=6 for p,q in zip(points,points[1:])), 'four spaced measurements')
    need(all(abs(int(bat)*10-int(raw))<=10 and 0<int(cpu)<90 and int(zones)>=13 and 0<int(peak)<95000
             for _,_,raw,bat,cpu,zones,peak in points),'public temperatures')
    need(log('audio-finish')==src['probe-preserved-audio11'],'audio state')
    return dict(boot=BOOT,previous=OLD,kernel='7.2.8',os='5.3.0.26',audio=11,headers=800,digest=RPM,modules=138,
                restart_initiated_by_probe=False,hadk2_booted=False,observed_ordinary_boot=True,early_log_s=float(get(early,'retained_first')),
                scanout_lit=int(get(early,'lit_samples')),handoff_ms=int(get(early,'finished_ms')),lock_state='locked',visible_lockscreen_verified=False,
                startup_pass=14,startup_total=17,pending=baseline['pending'],android_pending=android['pending'],ahb=31,
                thermal=[dict(seconds=float(t),battery_deci_c=int(r),battery_c=int(bat),cpu_c=int(cpu)) for _,t,r,bat,cpu,_,_ in points],
                thermal_surface=False,pressure='normal',psi_monitors=2,pressure_response_proven=False,
                hal15_mapped=True,real_af=False,watchers=len(watch),ims_event_script=True,system_failures=0,user_failures=1,
                empty_mail_account_marker=True,hybris_active=True,display_active=True,qt_sensor_active=True,
                negative_module_tests=negative,release_accepted=False,physical_rollback=False)
if __name__=='__main__':
    print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
