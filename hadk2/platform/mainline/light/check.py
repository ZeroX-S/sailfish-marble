"""Read-only replay. No access to the device. Measured and simulated inputs are distinct."""
from pathlib import Path
from live import sha,need,here
from abi import compare,inspect
import json,re,sys,tarfile,runpy
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
AFTER='87cd69b756c38152156a1c8c2e55d65eb102439e4995365f0136f17bc860c965'
BEFORE='45baf6ed569125dd238d64801dd1c88a5170a532ee7ef79ad513793519cb63f1'
def items(s,*keys):
    for key in keys:need(key in s,key)
def once(s,pat):
    matches=re.findall(pat,s,re.M)
    need(len(matches)==1,pat)
    return matches[0]
def integer(s,pat):return int(once(s,pat))
def trial(d,name):
    log=(d/(name+'.log')).read_text()
    items(log,'boot='+BOOT,'phone_probe_exit=0|log=','cleanup=0','sensorfwd=28900|start=7980384','lipstick=14607|start=4401','mce=335|start=301')
    need('automatic_restore=' not in log and log.count('override=b false\n')>=2,name)
    return log
def timing(text):
    items(text,'boot='+BOOT,'cleanup=0|panel=4|lock=s "locked"|global=0|active_probes=0')
    need(text.count('trace_loss=0')==2,'trace buffers')
    steps=sorted((float(stamp),key) for stamp,key in re.findall(r'^(\d+\.\d+) (.+)$',text,re.M))
    def when(x):
        found=[t for t,z in steps if z==x]
        need(len(found)==1,x)
        return found[0]
    on=when('phase=on')
    low=when('level=1')
    fail=when('ok=0')
    power=when('msm_dsi_host_power_on issuer=driver')
    panel=when('drm_panel_enable issuer=driver')
    off=when('phase=off')
    need(on<low<fail<power<when('drm_panel_prepare issuer=driver')<panel<off<when('level=0')<when('drm_panel_disable issuer=driver')<when('msm_dsi_host_power_off issuer=driver'),'order')
    need([z for t,z in steps if low<t<fail]==['backlight_device_set_brightness issuer=mce','xiaomi_m16t_bl_update_status issuer=mce','dsi_host_transfer issuer=mce'],'dispatch')
    writes=[(t,int(z[6:])) for t,z in steps if z.startswith('level=')]
    replies=[(t,z) for t,z in steps if z.startswith('ok=')]
    need(len(writes)==len(replies)>5 and all(start<end and (i==0 or rc=='ok=1') and (i+1==len(writes) or end<writes[i+1][0]) for i,((start,v),(end,rc)) in enumerate(zip(writes,replies))),'completion')
    need(panel<writes[1][0] and writes[1][1]==39 and max(v for t,v in writes)==859,'levels')
    return dict(early_level=1,write_lead_us=round((power-low)*1e6),failure_to_panel_enable_us=round((panel-fail)*1e6),write_count=len(writes),write_failures=1,screen_final=4)
def pair(s):
    t=integer(s,r'^frame=1\|t=(\d+)\|lux=0$')
    need(t>0 and int(once(s,r'^qt_begin=(\d+)\|uid=100000\|sensors=2$'))<t<integer(s,r'^qt_end=(\d+)\|light=1\|ambient=1\|ignored=0\|active=0,0$'),'Qt clock')
    items(s,f'qt_lux=1|t={t}|level=0',f'qt_ambient=1|t={t}|level=1','client_end=0|released=1')
    return t
def clients(s,mode):
    need('qt_environment=default' in s and s.count('mapped=1|uid=100000')==2,'ordinary loader')
    t=pair(s.split('released='+mode+'|client=light-reader')[0])
    items(s,f'released={mode}|client=light-reader|timestamp={t}',f'released={mode}|client=sensors|timestamp=')
    sensors=re.findall(r'^sensor\|(Q\w+)\|backend=sensorfw[.][a-z]+\|catalog=1\|matched=1\|started=1\|callbacks=(\d+)\|increasing=(\d+)\|span=\d+\|active_after=0$',s,re.M)
    need({k for k,*_ in sensors}=={'QAccelerometer','QGyroscope','QMagnetometer','QCompass','QLightSensor','QAmbientLightSensor','QProximitySensor','QOrientationSensor'} and len(sensors)==8,'registration')
    need(all(v=='1' and n=='1' for k,v,n in sensors if k in ('QLightSensor','QAmbientLightSensor')),'qt channel')
    return t
def simulated(s,pre,power=4):
    items(s,'module_count=25|display_match=1|state_driver=1','memory=s "normal"|settings=v i 95','exit_mce=0','private_cycle=finished|no_device=1','driver=tmpfs|ui=private','physical_display=absent|audio=absent|home=empty|binder=absent|power=absent')
    need(re.findall(r'^ack=1\|old_power=(\d+)\|entry=(\d+)\|before_ack=(\d+)\|new_power=0$',s,re.M)==[(str(power),str(pre),str(pre))]*2,'pre-write')
    need(s.count('ack=0|old_power=0|entry=0|before_ack=0|new_power=4')==2,'off')
    need(re.search(r'^sample=34\|.*state=s "off"\|power=4\|level=0$',s,re.M),'final')
def main(d):
    def log(n):
        p,=d.glob(n+'-20261219-*.log')
        t=p.read_text()
        items(t,BOOT)
        return t
    state=log('post')
    items(state,'fingerprint='+AFTER,'display=not-installed','level=v i 95','override=b false','identity=sensorfwd|pid=28900|start=7980384',
       'remaining=0|failed=0|power=4|gpu=suspended|slpi=running|suspend=0','audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    need(state.count('.ko: OK')==6 and state.count('NRestarts=0|ActiveState=active')==2 and 'startup_pin=' not in state,'guard')
    items(log('before'),'fingerprint='+BEFORE)
    items(log('fades'),'invalid=23|','count=POWER_UP|23')
    trace=timing(log('wake-trace'))
    a=compare(d)
    need(a['same_exports'] and a['same_libs'] and a['bind_now'] and a['added']==['memcmp','strcpy'] and not a['removed'],'display abi')
    for k,expect in [('before1',21),('read1',82)]:
        s=trial(d,k)
        t=pair(s)
        items(s,f'relayed={t} 0|',f'relay_sent={t}|lux=0','memory=(\'normal\',)','bus=3|((uint64 0, uint32 0),)',f'bus=6|((uint64 {t}, uint32 0),)','after_release=both|((uint64 0, uint32 0),)')
        need(integer(s,r'^als_observe=6[|].*setting=95[|]out=(\d+)$')==expect and integer(s,r'^als_observe=19[|].*setting=95[|]out=(\d+)$')==21,k)
    s=trial(d,'all2')
    items(s,'loaded=23|expected=23','sample=original|memory=s "unknown"|watchers=0','all_modules=ready')
    need(s.count('memory=s "normal"|watchers=2|display=s "off"|value=v i 95')==2 and s.count('loaded=24|expected=24')==2 and s.count('|status=0')==3,'watchers')
    for i,pre,power in [(1,1,4),(2,0,4),(3,1,4),(4,1,4),(7,1,0)]:
        simulated(trial(d,'delay'+str(i)),pre,power)
    rpm=trial(d,'rpm2')
    simulated(rpm,0)
    items(rpm,'isolated_transaction=passed|scripts=1|rollback=798|wrong_base=refused|phone_installed=0','99-marble-light.conf: FAILED')
    need(sha((d/'pack2/display.rpm').read_bytes())=='90add40ee10646d448c267239a30541002109e71e16abf93a89a91d4d5f0c05c','rpm')
    for k in range(1,5):
        t=trial(d,'cycle'+str(k))
        simulated(t,int(k==2))
        c=re.findall(r'^sample=\d+[|]lux=\(tu\) (\d+) (\d+)[|]state=s "on"[|]power=0[|]level=(\d+)$',t,re.M)
        obs=[tuple(map(int,r)) for r in c]
        need(obs and len(obs)>=4,'observations')
        init=integer(t,r'^target=0[|]t=(\d+)$');high=integer(t,r'^target=2500[|]t=(\d+)$')
        need(0<init<high and t.count('released=')==2,'trigger')
        if k<=2:need((init,0,859) in obs and (high,2500,4095) in obs,'response')
        if k==3:need(all(not ts and not v for ts,v,l in obs) and obs.count((0,0,3357))>=3,'absent')
        if k==4:need((0,0,3357) in obs and any(ts==init and 859<l<3357 for ts,v,l in obs) and any(ts==high and l>859 for ts,v,l in obs),'delayed')
    path=runpy.run_path(str(here/'qt-trial.py'))
    payload=path['payload'](d)
    for k in ['active1','active2','undo1']:
        with tarfile.open(d/(k+'.tar')) as tf:
            for fn,v in payload.items():need(tf.extractfile(fn).read()==v,fn)
    old,_,oldlibs,_=inspect((d/'qt-stock.so').read_bytes())
    new,_,newlibs,now=inspect((d/'qt1/libqtsensors_sensorfw.so').read_bytes())
    need(old==new and len(new)==2 and now and newlibs==oldlibs+['ld-linux-aarch64.so.1'],'qt api')
    s=trial(d,'trial1')
    items(s,'refused=plugin-only','paths=13|only_change=/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so','updated='+AFTER+'|unrelated=795','qt_transaction=pass|reverted=798|pre=executed|live_root=unchanged','triple=pass|live=unchanged')
    need(s.count('|light=1|ambient=0|ignored=1|active=0,0')==2,'original loss')
    stamps=[clients(s[s.index('mode=private|'):s.index('mode=restored|')],'private')]
    for i,mode in [(1,'apply'),(2,'live')]:
        t=trial(d,'active'+str(i))
        items(t,'qt_default=pass|action='+mode+'|verified=3|rollback=simulated','|set='+AFTER,'disk_inode=664116')
        need(t.count('existing=lipstick|pid=14607|inode=665121')==2 and t.count('existing=jolla-camera|pid=16447|inode=665121')==2,'app lifetime')
        stamps.append(clients(t,'live'))
    need(stamps==sorted(set(stamps)) and len(stamps)==3,'freshness')
    raw=(d/'fields1.log').read_text()
    items(raw,BOOT,'source=tcs3701|type=ambient_light|uid=100000','event=1|data_count=4|quality=3|lux=0|raw=50.4694','measured=1|lux=0','events=1|public=1|malformed=0|closed=1','phone_probe_exit=0')
    items(log('next'),'module=sensorfwd|state=active|pid=28900','module=lipstick|state=pending','light_policy=pending','activation_probe=complete|unmet=8')
    return dict(boot=BOOT,rpm_headers=798,previous=BEFORE,current=AFTER,unrelated=795,qt_sensor_api_exports=2,qt_current_first_events=stamps[1:],qt_normal_path=True,qt_channels_open_close=8,existing_shell_and_camera_pending=True,
        upstream_lux=0,raw_field=50.4694,physical_nonzero_proven=False,physical_proximity_proven=False,measured_wake=trace,
        isolated_mce=dict(modules=24,memory_watchers=2,placeholder_output_percent=82,dark_output_percent=21,
        simulated_brightness=[859,4095],simulated_no_event=3357,display_rpm='1.122.7-2',display_pkg_rollback=True),
        installed_display_module=False,restarted_mce=False,unchanged_audio=11,device_reboot=False,flashed=False,release_accepted=False)
if __name__=='__main__':print(json.dumps(main(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
