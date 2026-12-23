"""Replay the live phone checks, retaining the failures as release gaps."""
import re,sys,hashlib,json
from pathlib import Path
boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def need(ok,expected):
    if not ok:raise ValueError(expected)
def check(d):
    def read(name,*expected):
        s=(d/name).read_text()
        for item in expected:need(item in s,(name,item))
        return s
    def log(k,*expected):
        p,=d.glob(k+'-20261219-*.log')
        return read(p.name,boot,*expected)
    h=log('on-phone','audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607',
          'temporary=0|failed_units=0|bl_power=4|gpu=suspended|deep_success=0',
          'media_alias=/run/media/defaultuser|route=1|rule=1','ims_poller=1|ims_events=0',
          'alternate_renderer_installed=no','sensor_features=23|light=1','display_brightness=v i 95',
          '5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96  /proc/28900/root/usr/lib64/sensord-qt5/libalssensor-qt5.so')
    need(h.count('NRestarts=0|ActiveState=active')==9 and h.count('.ko: OK')==6 and h.count('package=')==10,'service or audio')
    ifp,=re.findall(r'^counts=798\|unique=797\|fingerprint=([0-9a-f]{64})$',h,re.M)
    lip,disk=re.findall(r'live_platform=(\d+)\|disk_platform=(\d+)\|same=0',h)[0]
    need(lip!=disk,'old shell')
    log('hybris-current','rollback=verified|package_headers=798|files=stock','negative=uncoordinated-upgrade-rejected')
    for n in ['hybris-apply','hybris-new-process']:
        s=log(n,'desktop_platform_inode='+lip,'candidate='+ifp,'cleanup=0','egl_native=fixed|stderr=0',
              'dispatch=pass|cycles=64|window_size=192|buffer_size=168|destroyed=128',
              'buffer=pass|dims=64x64|stride=64|pixels=4096|releases=2',
              'buffer=pass|dims=103x67|stride=128|pixels=6901|releases=2')
        if n=='hybris-apply':need('summary=rollback|ok=20|failed=1' in s and 'installed=marble1|changed_elf=1' in s,n)
        fixed=s.split('\nmode=fixed\n')[1]
        need('summary=fixed|ok=21|failed=0' in fixed and 'missing=0' in fixed and
             len(set(re.findall(r'^load\|(/usr/lib64/[^|]+)\|ok$',fixed,re.M)))==22,n)
    egl=log('adreno-link-fixed','phase=stock|stderr=1|missing=1','rollback_test=pass','clean=0')
    need(egl.count('phase=fixed|stderr=0|missing=0')==2,'egl')
    log('als-before','subscribed=1|override=1','frames=0','cleanup=0')
    a=log('als-after','frames=1','finished=standby|override=b false|cache=(tu) 0 0','cleanup=0')
    t,=re.findall(r'^frame=1\|t=([1-9]\d*)\|lux=0$',a,re.M)
    need(a.count('|t='+t+'|lux=0')==7,'sensor event')
    for k in ['light-qt','qt-profile']:
        a=log(k,'light=1|ambient=0|ignored=1|active=0,0','light=1|ambient=1|ignored=0|active=0,0','cleanup=0')
        early,last=re.findall(r'^frame=1\|t=(\d+)\|lux=0$',a,re.M)
        need(int(last)>int(early)>0 and 'qt_ambient=1|t='+last+'|level=1' in a and
             'qt_lux=1|t='+last+'|level=0' in a and a.count('after_qt=(tu) 0 0|override=b false')==2,k)
    trial=read('channel-view-20261219-182701.log','trial=pass|installed_and_removed=1|unchanged=796','cleanup=0')
    need(re.findall('light=(true|false)[|]backlight=true[|]visible=(true|false)',trial)==[('false','false'),('true','true'),('false','false')],'DeviceInfo')
    log('channel-install','profile=installed|rollback_test=pass|ssu=23','qml: light=true|backlight=true|visible=true')
    log('channel-activate','before=as 15 ','after=as 9 ','failed=0|goodix=enabled','preserved=11')
    cycles=[]
    for k in ['locked-cycle','locked-owners','locked-member']:
        a=log(k,'loss=0','cleanup=0|panel=4|lock=s "locked"|failed=0','requested=display-off')
        seen=re.findall(r'^sample=([\d.]+)\|state=s "(\w+)"\|active=(.)\|power=(.)\|driver=(\d+)\|lux=\(tu\) (\d+) (\d+)',a,re.M)
        need(len(seen)>=3 and seen[0][1:]==seen[-1][1:]==('off','0','4','0','0','0'),k)
        need(all(r[1:5]==('on','1','0','859') and r[6]=='0' and float(seen[0][0])<int(r[5])/1e6<float(r[0])+.1 for r in seen[1:-1]),'panel')
        errors=[float(t) for t in re.findall(r'^(\d+[.]\d+) kgsl_gen7_irq_status status=.*AHBERROR',a,re.M)]
        need(len(errors)==2,'irq')
        for timestamp,err in zip((4160,8320),errors):
            def batch(what):
                at,=re.findall(r'^(\d+[.]\d+) adreno_cmdbatch_'+what+' ctx=21 ts='+str(timestamp)+' ',a,re.M)
                return float(at)
            need(batch('submitted')<err<batch('retired'),k)
        cycles.append({'active_samples':len(seen)-2,'lux_timestamp_us':int(seen[1][5]),'ahb':len(errors)})
    need(len({c['lux_timestamp_us'] for c in cycles})==3,'stale lux')
    log('locked-member','shared_confirmed=12,14,','owner=unknown|ctx=21|type=GL|lipstick=0','kgsl_context_create ctx=21','kgsl_context_destroy ctx=21')
    a=log('ctx-confirm')
    need(len(re.findall('ctx=(?:12|14)[|]rpm=harbour-audio-diagnostic-0.1.0-3.aarch64[|]pid=23765[|]start=22052',a))==2,'owner')
    native=log('area-pair')+log('area-depth')
    other=read('compare2/run.log','exit=0','trace_loss=0')
    need(re.findall(r'^(?:region|pixel)=.*$',native,re.M)==re.findall(r'^(?:region|pixel)=.*$',other,re.M),'equal RGB')
    for trial,count,expected in [(native,16,16),(other,16,0),(log('adreno-guard'),4,4)]:
        need(trial.count('AHBERROR')==expected and trial.count('pixel=')==count and trial.count('|rc=0')==count//2 and 'trace_loss=0' in trial and 'cleanup=0' in trial,'graphics')
    read('nested2/run.log','after_egl=64x64|native_equal=0','swapped=1|attached=0x0|server_error=0','wire=tiny|size=64x64|buffer=17|parent=not-submitted|child=committed|display=off','native_attached_size=failed','cleanup=0')
    undo=log('rollback-group','ordered_reverse=passed|touched=10|scope=tmpfs|scriptlets=0|production_revert=0','cleanup=0')
    counts=[int(v) for v in re.findall('stage=.*?[|]count=(\\d+)',undo)]
    need(counts==[798,798,797,796,796,795] and 'stage=live|count=798|digest='+ifp in undo and 'stage=initial|count=795|digest=4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3' in undo,'undo sequence')
    return dict(boot=boot,kernel='7.2.8',headers=798,unique=797,digest=ifp,hybris_new_processes=[21,21],desktop_original_mapping=True,
        vendor_renderer=True,mesa_deployed=False,stock_irq_before=16,alternate_irq=0,stock_irq_after=4,alternate_window_metadata_ok=False,
        sensorfwd=28900,light_feature=True,ssu_count=23,advertised_channels=9,panel_cycles=cycles,physical_light_change=False,
        proximity_transition=False,mce_activated=False,ims_event_loop_activated=False,audio=11,rollback_isolated=counts,
        reboot=False,flash=False,physical_rollback=False,release_accepted=False)
if __name__=='__main__':
    print(json.dumps(check(Path(sys.argv[1])),indent=2))
