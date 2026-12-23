#!/usr/bin/env python3
"""Read-only analysis of an ordinary boot on the existing 7.2.8 phone.
Exit 1 for incomplete checks and 2 for incomplete or mixed-source evidence.
This is not a test of the hadk2 image, wake/sleep or sensor response curves.
"""
import argparse,json,re,sys,uuid,runpy
from pathlib import Path
def check(ok,msg):
    if not ok:raise ValueError(msg)
def unique(pattern,text):
    found=re.findall(pattern,text,re.M)
    check(len(found)==1,pattern)
    return found[0]
def extract(text,key):
    return unique('^'+re.escape(key)+r'=(.*)$',text)
def module_set(state,activation):
    # Early probes emitted exactly three module rows without paths. The
    # current profile can have multiple libraries mapped by the same process.
    # Do not accept any path, mix profiles or count a duplicate as a module.
    found=[line for line in activation.splitlines() if line.startswith('module=')]
    mem='/usr/lib64/mce/modules/marble-mempsi.so'
    temp='/usr/lib64/dsme/marble-thermal.so'
    light='/usr/lib64/marble-als/libalssensor-qt5.so'
    expect={('mce',mem),('dsme-server',temp),('sensorfwd',light)}
    legacy='adaptation-marble-sensorfw-als-0.15.3-1.aarch64' in activation.splitlines()
    if legacy and all('|path=' not in item for item in found):
        expect={(n,None) for n,_ in expect}
    else:
        if 'adaptation-marble-mce-display-' in activation:
            expect.add(('mce','/usr/lib64/marble-als/display.so'))
        if 'adaptation-marble-sensorfw-als-0.15.3-4.aarch64' in activation:
            expect.add(('lipstick','/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so'))
            expect.add(('lipstick','/usr/lib64/libhybris-platformcommon.so.1.0.0'))
    owners={n:unique('^service='+n+r'\|MainPID=([1-9][0-9]*)\|NRestarts=0\|ActiveState=active\|$',state)
            for n in ('mce','sensorfwd')}
    owners['lipstick']=extract(state,'lipstick')
    seen=set()
    for row in found:
        match=re.fullmatch(r'module=([a-z-]+)\|state=active\|pid=([1-9][0-9]*)(?:\|path=(/[^|]+))?',row)
        if match is None:return False
        name,pid,path=match.groups()
        if (name,path) in seen or pid!=owners.get(name,pid):return False
        seen.add((name,path))
    return seen==expect

def evaluate(records,previous):
    def read(name):return records[name]
    state,early,audio,cam,activation,events=(read(k) for k in
        ('current','boot-boundary','probe-preserved-audio11','probe-running-camera','next-start','gpu-events'))
    boot=extract(early,'boot')
    check(str(uuid.UUID(boot))==boot and str(uuid.UUID(previous))==previous,'noncanonical ID')
    for k,txt in records.items():
        check(extract(txt,'boot')==boot,'mixed boot in '+k)
    for key in ('boot_id','end'):check(extract(early,key)==boot,'stale boot record')
    check(extract(events,'end')==boot,'mixed GPU log')
    check(extract(early,'kernel')=='7.2.8' and 'Marble' in extract(early,'model'),'wrong device')
    power=extract(early,'marble-boot-feedback.Result')
    services=['marble-boot-feedback','marble-halium-hwc2-prepare','marble-halium-sensor-prepare',
              'droid-hal-init','marble-halium-hwc2-session','start-user-session','display']
    ext4=[l for l in state.splitlines() if l.startswith('/sys/fs/ext4/')]
    check(ext4 and all(re.fullmatch(r'/sys/fs/ext4/[^/]+/errors_count=\d+',l) for l in ext4),'incomplete ext4 rows')
    check(all(re.fullmatch(r'[1-9][0-9]*',extract(state,n)) for n in ['lipstick','pulseaudio']),'invalid desktop pid')
    checks={'new_boot_id':boot!=previous,'system_units':int(extract(state,'system_failed'))==0,
            'ext4':all(l.endswith('=0') for l in ext4),
            'slot_a':bool(re.search(r'^marble_ab=check\|slot=a\|.*active=1\|.*successful=1\|unbootable=0\|primary_crc32=pass\|backup_crc32=pass$',state,re.M)),
            'handoff':int(extract(early,'started_ms'))<int(extract(early,'ready_ms'))<int(extract(early,'finished_ms')) and power=='success' and extract(early,'status')=='handoff-complete' and extract(early,'report')=='valid'
                 and all(extract(early,k)=='1' for k in ('resources_released','initial_verified','mce_initial_ready'))
                 and extract(early,'master_held')=='0' and extract(early,'stage_mask')=='31'
                 and int(extract(early,'lit_samples'))==int(extract(early,'visible_samples'))>0
                 and int(extract(early,'own_framebuffer'))!=int(extract(early,'handoff_framebuffer')),
            'service_results':all(extract(early,k+'.Result')=='success' and extract(early,k+'.ExecMainStatus')=='0'
                       and extract(early,k+'.NRestarts')=='0' for k in services),
            'graphics_first_attempt':extract(early,'graphics_failure_s')=='' and float(extract(early,'graphics_ready_s'))>0,
            'early_log_present':0<=float(extract(early,'retained_first'))<=0.5 and float(extract(early,'retained_last'))>=float(extract(early,'finished_ms'))/1000,
            'reported_kernel_errors_absent':all(int(extract(early,n))==0 for n in ['iris_misses','kernel_oops','adc_errors','watchdog_errors','blocked_markers','kgsl_pm_underflow'])}
    event_lines=[l for l in events.splitlines() if l.startswith('[')]
    details=re.findall(r'CP_RL_ERROR_DETAILS_0:(0x[0-9a-f]+) CP_RL_ERROR_DETAILS_1:(0x[0-9a-f]+)',events)
    checks['no_kgsl_ahb']=not event_lines and int(extract(early,'kgsl_ahb'))==int(extract(early,'kgsl_ahb_now'))==0
    checks['same_desktop_audio']=extract(audio,'audio11')==f"preserved|top_legacy=Y|tdm_endpoint=2|pulse={extract(state,'pulseaudio')}|lipstick={extract(state,'lipstick')}" and len(re.findall(r'^.+[.]ko: OK$',audio,re.M))==6
    installed=extract(cam,'installed')
    expected='b2b597e212268d36acadeaa57ce609c405ffacd8be84c06d40d80893f18a6224'
    checks['camera_hal15_mapped']=installed=='adaptation-marble-native-camera-hal-0.1-15.aarch64|disk='+expected and extract(cam,'camera_runtime')=='matches' and bool(re.search(r'^provider_count=1\|isp_count=3\|running='+expected+'$',cam,re.M))
    checks['service_modules']=module_set(state,activation)
    checks['memory_psi']=extract(activation,'psi_monitors')=='2|state=loaded' and extract(activation,'memory') in ('s "normal"','s "warning"','s "critical"')
    bat=int(unique(r'^battery_temperature=i (-?[0-9]+)$',activation))
    cpu=int(unique(r'^core_temperature=i (-?[0-9]+)$',activation))
    checks['thermal_samples']=abs(10*bat-int(extract(activation,'battery_dc')))<=15 and -50<=bat<=200 and -50<=cpu<=200
    checks['runtime_checklist']=extract(activation,'activation_probe')=='complete|unmet=0'
    # The service can remain active while Android init is blocked in exec.
    watcher=runpy.run_path(str(Path(__file__).resolve().parent/'android-init/progress.py'))
    host_pid=unique(r'^service=droid-hal-init\|MainPID=([1-9][0-9]*)\|NRestarts=0\|ActiveState=active\|$',state)
    container=watcher['evaluate'](read('android-progress'),boot,host_pid)
    checks['android_init']=container['ready']
    return dict(boot=boot,previous=previous,checks=checks,android=container,ready=all(checks.values()),
        pending=[k for k,v in checks.items() if not v],retained_gpu_events=len(event_lines),
        details=[dict(register0=a,register1=b,events=details.count((a,b))) for a,b in sorted(set(details))],
        excluded=['actual ALS brightness steps','surface thermal model','audio listening','suspend and resume','hadk2 hardware boot'])
def load(base,prefix):
    return {k:(base/(prefix+k+'.log')).read_text() for k in
        ('current','boot-boundary','probe-preserved-audio11','probe-running-camera','next-start','gpu-events','android-progress')}
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('directory',type=Path)
    p.add_argument('--previous',required=True);p.add_argument('--prefix',default='post-')
    a=p.parse_args()
    try:report=evaluate(load(a.directory,a.prefix),a.previous)
    except (ValueError,OSError,KeyError) as err:
        print('Invalid evidence:',err,file=sys.stderr);sys.exit(2)
    print(json.dumps(report,indent=2))
    sys.exit(0 if report['ready'] else 1)
