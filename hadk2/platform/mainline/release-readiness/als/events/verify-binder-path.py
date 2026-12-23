#!/usr/bin/env python3
"""Verify the production ingress and isolated consumers. No device access."""
import sys,json,re,subprocess,hashlib
from pathlib import Path
from headers import check,digest
from verify import exact,one,BOOT,QT,ORIGINAL,PIN,qt_events
from policy import CANDIDATE
path=Path(__file__).resolve().parents[1]/'binder'
sys.path.insert(0,str(path))
from compose import compose,SYMS,sha
from passthrough import bundle,CLIENT
from scoped import scoped
from combined import combined

MODULE='/usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so'
SYSTEM='/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so'
CASES=[
('events2','normal',None),('repeat2','normal',None),
('side-control2','stock','control2'),('side-channel1','patched','channel1'),
('side-candidate1','both','candidate1'),('side-repeat1','both','candidate1'),
('scope3','path','scope3'),('scope4','rpm','scope4'),
('joined2','combined','combined2'),('joined3','combined','combined2')]
IDS=['sensorfwd=7872|start=2664','mce=335|start=301','dsme-server=328|start=297',
     'lipstick=14607|start=4401','pulseaudio=14539|start=4396','usb_moded=994|start=853']
SOURCES={'sensors/alssensor/alssensor.cpp':'efd830801559d85d8ff5773ab081e3b40664784c36f06b8fc05c787284cc2929',
 'adaptors/hybrisalsadaptor/hybrisalsadaptor.cpp':'f10859aa93c63669da2fc573e83470cd83ec4c9873707fae5f444106e5a3e833',
 'core/hybrisadaptor.cpp':'f12e4e780a5bbbe6b1baaa59d42f3572e3c15c7c26b7bf086c50b489c35dd79e',
 'core/hybrisbackend_binder_hidl.cpp':'57ca9f30867f309692f5b4db8fd3415dae6859d6d06c44ba4d1b1d4121491453',
 'core/hybrisbindertypes.h':'2e99425b39b30e5efb0118b5f0dae4cea5299950611b12ec50de435e619a125a'}
def source(d,previous):
    sf=d.parents[1]/'marble/native-peripherals/sensorfw'
    for k,h in SOURCES.items():check(digest(sf/k)==h,k)
    orig=(sf/'sensors/alssensor/alssensor.cpp').read_text()
    fixed=(previous/'build8/sensorfw/sensors/alssensor/alssensor.cpp').read_text()
    check('previousValue_.value_ = value.value_;' in orig and 'previousValue_ = value;' not in orig,'stock snapshot')
    check('previousValue_ = value;' in fixed and 'value.timestamp_ <= lastStamp_' in fixed,'channel fix')
    check('d->timestamp_ = quint64(data.timestamp * .001);' in (sf/'adaptors/hybrisalsadaptor/hybrisalsadaptor.cpp').read_text(),'units')
    s,symbols=compose(d)
    check(digest(d/'events2.sh')=='ca088c7987d26b91462fe0333b9486ceb976a515ebbff29402c24603904fe837' and s==(d/'events2.sh').read_text(),'trace script')
    check(symbols==json.loads((d/'events2.json').read_text()) and len(symbols)==11,'ELF')
    identity=(d/'als-path-20261219-075315.log').read_text()
    for lib in {r['plugin'] for r in symbols.values()}:
        h,={v['sha256'] for v in symbols.values() if v['plugin']==lib}
        exact(identity,h+'  '+lib,h+'  /proc/7872/root'+lib)
        one(identity,r'^mapped=[0-9]+\|'+re.escape(lib)+'$')
    exact(identity,'boot='+BOOT,'end='+BOOT,'sensorfwd=7872','hal=2806')
    c=d/'client1'
    check(digest(c/'als-session')==CLIENT and digest(c/'inputs.sha256')=='bd0d42a99716c36be20e87c4ec7e5e3f27c9b8748faf4c1bfc2024ac2b11928a','client')
    check((c/'als-session.c').read_bytes()==(path/'als-session.c').read_bytes() and
          (c/'compile.sh').read_bytes()==(path/'compile-client.sh').read_bytes(),'build inputs')
    for ln in (c/'inputs.sha256').read_text().splitlines():
        h,k=ln.split('  ')
        file=d.parent/'usb-supply-20261219'/k if k.startswith('tools/') else c/Path(k).name
        check(digest(file)==h,k)
    exact((c/'build.log').read_text(),'boot='+BOOT,'end='+BOOT,'production_pid=7872','final_pid=7872','input_archive=verified',
          'scope=tmpfs|client=one-als|cpu=0|jobs=1|vmem_kib=180224',CLIENT+'  als-session','private_build_cleaned=yes|rc=0','exit=0')
    n,t=one((c/'transfer.log').read_text(),r'^archive_bytes=(\d+)\|seconds=([\d.]+)\|rate_limit=1048576$')
    check(int(n)/float(t)<=1048576,'transfer')
    return len(symbols)
def sample(text,kind):
    run=one(text,r'^run=(marble-als-session[.]\w+)$')
    check(text.splitlines()[-1].startswith('phone_probe_exit=0|log='),'completion')
    for line in IDS+['boot='+BOOT,'override=b false','display=4','failed=0','MainPID=2806','NRestarts=0',
                     'ActiveState=active','bus=71|socket=4750']:
        check(text.splitlines().count(line)==2,line)
    exact(text,'trace_cleanup=0|root_tracing=0|remaining=0','cleanup=0','scope=als|event_fork=1|thread_filter=on|events=11','trace_loss=0')
    check(sorted(re.findall(r'^enabled=(\w+)$',text,re.M))==sorted(SYMS),'missing probe')
    modes=('normal','standby') if kind=='normal' else ('standby',)
    check(re.findall(r'^mark=(.*)$',text,re.M)==[m+k for k in modes for m in ('trial=','ended=')],'phase labels')
    check(re.findall(r'^phase=(\w+)\|',text,re.M)==list(modes),'session labels')
    check(len(re.findall(r'^frames=0$',text,re.M))==len(modes) and not re.search(r'^frame=',text,re.M),'production frames')
    expected=[]
    for mode in modes:
        part=one(text,r'(?s)^phase='+mode+r'\|uptime=[\d.]+\n(.*?)^finished='+mode+r'\|override=b false\|cache=\(tu\) 0 0$')
        start=int(one(part,r'^client=als\|uid=100000\|mode='+mode+r'\|connected=1\|time=(\d+)$'))
        stop=int(one(part,r'^client_end=0\|released=1\|time=(\d+)$'))
        exact(part,'subscribed=1|override='+str(int(mode=='standby')),'frames=0')
        check(re.findall(r'^cache=(.*)$',part,re.M)==[str(k)+'|t=0|lux=0' for k in range(7)],'old snapshots')
        check(2_700_000<stop-start<4_000_000,'duration')
        seq=['als_lux','als_begin','als_start']
        if mode=='standby':
            ns=int(one(text,r'^event=als_sample\|stamp=([1-9]\d*)\|handle=51\|kind=5\|scalar=0$'))
            us=int(one(text,r'^event=als_input\|stamp=([1-9]\d*)\|lux=0\|last=0$'))
            check(start<us<stop and ns//1000==us,'real timestamp conversion')
            seq+=['als_activate|handle=51|active=1',f'als_sample|stamp={ns}|handle=51|kind=5|scalar=0',
                  f'als_input|stamp={us}|lux=0|last=0']
        seq+=['als_lux']*6
        if mode=='standby':seq+=['als_activate|handle=51|active=0']
        seq+=['als_end','als_stop','als_lux']
        body=one(text,r'(?s)^mark=trial='+mode+r'\n(.*?)^mark=ended='+mode+'$')
        check(body.splitlines()==['event='+x for x in seq],mode+' event order')
        expected.extend(seq)
    check(re.findall(r'^event=(.*)$',text,re.M)==expected,'unexpected event')
    for key,n in [('lux',8),('begin',1),('end',1),('start',1),('stop',1)]:
        exact(text,f'hits=als_{key}|count={n*len(modes)}')
    return dict(run=run,source=kind,hal_ns=ns,channel_us=us,lux=0,delay_us=us-start,unchanged_value_dropped=True,live_frames=0)

def consume(text,kind):
    r=sample(text,kind)
    if kind=='normal':return r
    t=r['channel_us']
    mode=kind if kind in ('stock','patched') else 'both'
    enabled=mode=='both'
    ready=mode!='stock'
    channel=PIN['libalssensor-qt5.so'] if ready else ORIGINAL
    plugin=PIN['libqtsensors_sensorfw.so'] if enabled else QT
    exact(text,'private_client_uid=100000|snapshot_adaptor=1|channel=1|binder_plugin=0',
          'isolation='+mode+'|host_bus=absent|net=lo|sysfs=0|hal=0|input=0',
          'case='+mode,'endcase='+mode,'observe='+mode+'|round=1','finished='+mode+'|round=1',
          'private_sensor_service=finished|mode='+mode,'after_release='+mode+'|((uint64 0, uint32 0),)',
          'qt_plugin='+plugin,'relay_ready=1',f'relay_sent={t}|lux=0','relay_closed=1',
          'private_view=complete|system_bus_used=0|source=single-observed-sample')
    one(text,r'^daemon=\d+\|channel='+channel+'$')
    forward=float(one(text,r'^relayed='+str(t)+r' 0\|uptime=([\d.]+)$'))
    check(0<forward*1e6-t<5e6,'forward timing')
    begin=int(one(text,r'^qt_begin=(\d+)\|uid=100000\|sensors=2$'))
    end=int(one(text,r'^qt_end=(\d+)\|light='+str(int(ready))+r'\|ambient='+str(int(enabled))+r'\|ignored='+str(int(not enabled))+r'\|active=0,0$'))
    check(begin<t<forward*1e6<end,'consumer not active')
    check(qt_events(text,'lux')==([(t,0)] if ready else []),'lux event')
    check(qt_events(text,'ambient')==([(t,1)] if enabled else []),'ambient event')
    polls=re.findall(r'^bus=(\d+)\|\(\(uint64 (\d+), uint32 (\d+)\),\)$',text,re.M)
    check([int(i) for i,_,_ in polls]==list(range(1,13)) and all(v=='0' for _,__,v in polls),'private bus')
    seq=[int(u) for _,u,_ in polls]
    cut=seq.count(0)
    check((2<=cut<=10 if ready else cut==12) and seq==[0]*cut+[t]*(12-cut),'cache')
    r.update(bus_fresh=12-cut,qt_lux=int(ready),qt_ambient=int(enabled),release_empty=True)
    if kind in ('path','rpm','combined'):
        exact(text,'plugin_visible=100000',SYSTEM+': OK','sensor_module='+MODULE)
        check(text.count('sensor_module=')==1,'mixed plugins')
        if kind!='path':
            exact(text,'policy.rpm: OK','policy.rpm: digests OK','bundle_source=rpm|private_channel=1|system_qt_preserved=1','scoped_mode=755|'+MODULE)
    if kind=='combined':
        exact(text,'marble-light-check.so: OK','private_light=both|power=absent|display=absent|bus=isolated',
              'isolated_mce=complete|display_hardware=0','module=/usr/lib64/mce/modules/filter-brightness-als.so',
              'module=/usr/lib64/mce/modules/marble-light-check.so')
        one(text,r'^private_image='+CANDIDATE+r'\|pid=\d+\|caps=0\|binder=0$')
        one(text,r'^policy_complete=36\|wait_steps=\d+$')
        rows=[tuple(map(int,values)) for values in re.findall(
              r'^als_observe=(\d+)\|target=(\d+)\|active=(\d+)\|available=1\|raw=(-?\d+)\|filtered=(-?\d+)\|setting=50\|out=(\d+)$',text,re.M)]
        check([row[0] for row in rows]==list(range(1,37)),'MCE samples')
        index=next((k for k,row in enumerate(rows) if row[3]==0),36)
        check(6<=index<28,'MCE arrival')
        check([row[1:] for row in rows]==[(0,0,-1,400,50)]*3+[(5,0,400,400,55)]+
              [(5,1,400,400,55)]*(index-4)+[(5,1,0,0,5)]*(31-index)+[(1,0,-1,-1,50)]*5,'brightness')
        r.update(steps=len(rows),first_zero=index+1,private_policy=[55,5,50])
    return r

def trial(d,k):
    paths=list(d.glob('als-'+k+'-20261219-??????.log'))
    check(len(paths)==1,k)
    text=paths[0].read_text()
    check(text.endswith('phone_probe_exit=0|log='+paths[0].name+'\n'),k+' exit')
    return text
def verify(previous):
    d=previous.parent/'als-binder-20261219'
    n=source(d,previous)
    pre=(d/'als-ready-20261219-075334.log').read_text()
    post=(d/'als-binder-final-20261219-081314.log').read_text()
    check(post.startswith(pre),'tracefs or sensor baseline changed')
    exact(post,*IDS,'override=b false','display=s "off"','failures=0','trace=root-off|remaining=0|scratch=0',
          'MainPID=7872','NRestarts=0','private_qt_and_mce=absent','adaptation-marble-sensorfw-als-0.15.3-1.aarch64',
          ORIGINAL+'  /proc/7872/root/usr/lib64/sensord-qt5/libalssensor-qt5.so',
          QT+'  '+SYSTEM,'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    check(len(set(re.findall(r'^([\w.-]+\.ko): OK$',post,re.M)))==6,'audio unchanged')
    check('trace_hits=0' in (d/'als-uprobe-start-sample-20261219-075731.log').read_text(),'discarded initial trace')
    check('marble_als_start' in (d/'als-uprobe-read.sh').read_text() and
          'echo 1 > "$inst/events/uprobes/$name2/enable"' not in (d/'als-uprobe-read.sh').read_text(),'old incomplete trace')
    data=[]
    for prefix,role,tag in CASES:
        if tag:
            if tag=='combined2':payload,script=combined(d)
            elif tag.startswith('scope'):payload,script=scoped(d,from_rpm=(tag=='scope4'))
            else:payload,script=bundle(d,re.sub(r'\d+$','',tag))
            check(sha(payload)==digest(d/(tag+'.tar')) and script==(d/(tag+'.sh')).read_text(),tag+' identity')
        log=trial(d,prefix)
        result=consume(log,role)
        result.update(log=prefix,sha256=sha(log.encode()))
        data.append(result)
    check(len({r['run'] for r in data})==len(data) and len({r['hal_ns'] for r in data})==len(data),'duplicate')
    check([r['hal_ns'] for r in data]==sorted(r['hal_ns'] for r in data),'order')
    bad=0
    for prefix,key,expected in [('scope2','sensor_module='+SYSTEM,'path'),('joined1','als_observe=34','combined')]:
        f,=d.glob('als-'+prefix+'-20261219-??????.log')
        text=f.read_text()
        check(key in text and 'cleanup=68' in text and 'trace_cleanup=0|root_tracing=0|remaining=0' in text,prefix)
        # Even a false success footer should not promote an incomplete run.
        try:consume(text.replace('=68','=0'),expected)
        except ValueError:bad+=1
        else:raise ValueError(prefix+' accepted')
    for prefix in ['joined2','joined3']:
        log=trial(d,prefix)
        for key in ['boot='+BOOT,'sensorfwd=7872','client_end=0','released=1','subscribed=1','override=b false','display=4',
                    'scope=als','enabled=als_publish','event=als_start','event=als_end','active=0','event=als_input','last=0',
                    'kind=5','trace_loss=0','scalar=0','cache=4|','frames=0','relay_sent=','qt_lux=1','qt_ambient=1',
                    'after_release=both','sensor_module=','plugin_visible=100000','private_image=','als_observe=36','out=55',
                    'raw=0|filtered=0','bus=10|','policy.rpm: digests OK','trace_cleanup=0','remaining=0','phone_probe_exit=0',
                    'private_client_uid=100000','relay_closed=1','display_hardware=0','host_bus=absent','NRestarts=0']:
            check(key in log,key)
            try:consume(log.replace(key,'CORRUPTED',1),'combined')
            except ValueError:bad+=1
            else:raise ValueError('accepted '+key)
        for wrong in [re.sub('event=als_input[|]stamp=[0-9]+','event=als_input|stamp=1',log),
                      log.replace('event=als_input','event=als_publish\nevent=als_input',1),
                      re.sub(r'qt_lux=1[|]t=\d+',r'qt_lux=1|t=1',log),log.replace('frames=0','frames=1'),
                      log.replace('level=1\n','level=3\n',1)]:
            try:consume(wrong,'combined')
            except ValueError:bad+=1
            else:raise ValueError('false semantic pass')
    return dict(boot=BOOT,device='marble',sensorfw='0.15.3-1.18.1.jolla',binder='0.15.3-1.14.1.jolla',
        production_channel=ORIGINAL,trace_points=n,hardware_events=len(data),standby_control_pairs=2,
        trigger='unprivileged ALS session with temporary standbyOverride',handle=51,android_type=5,
        input_units='ns',delivered_units='us',physical_light_change=False,source_samples_relayed=8,
        live_socket_zero_frames=len(data),forwarded_qt_pairs=sum(r.get('qt_ambient',0) for r in data),
        scoped_rpm_trials=3,combined_policy_runs=2,full_service_activated=False,system_display_written=False,
        production_auto_brightness_accepted=False,hadk98=False,trace_registrations_remaining=0,audio_candidate=11,
        negative_cases=bad,observations=data)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
