#!/usr/bin/env python3
"""Recheck private HIDL registration and actual IHealth sample data offline."""
import re,json,sys
from pathlib import Path
from fixture import produce,sha,need,here
from first import render
from rules import BOOT,HEALTH
from analyze import exact
PROCESSES={'mce':(335,301),'dsme-server':(328,297),'sensorfwd':(7872,2664),'lipstick':(14607,4401),
           'pulseaudio':(14539,4396),'usb_moded':(994,853),'hwservicemanager':(1480,1486)}
MANAGER='/system/bin/hwservicemanager'
SERVICE='/vendor/bin/hw/android.hardware.health@2.1-service'
IFACE='android.hardware.health@2.1::IHealth/default'
PRIVATE='3656759dfcc1e3de1739d22e1aff879b3c5617fb5e7d9114dfdfe996393e88db'
START='139aefd6cb6cd20f9b33e567ace1bbd1c50b326284765560b9af992306eef986'
def one(s,reg):
    rows=re.findall(reg,s,re.M)
    need(len(rows)==1,reg)
    return rows[0]
def repeated(s,*fields):
    rows=s.splitlines()
    for x in fields:need(rows.count(x)==2,x)
def process(s):
    repeated(s,'boot='+BOOT+'|lxc=1445',*[f'process={k}|pid={pid}|start={when}' for k,(pid,when) in PROCESSES.items()])
def sample(s):
    refs=re.findall(r'^reference=([a-z_]+)\|([^\n]+)$',s,re.M)
    rec=dict(refs)
    need(len(refs)==len(rec)==12,'battery properties')
    exact(s,'power_ref=qcom-battmgr-wls|online=0','power_ref=qcom-battmgr-usb|online=1',
          'power_ref=ucsi-source-psy-pmic_glink.ucsi.01|online=1')
    raw=one(s,'^getHealthInfo -> (.+)$')
    pairs=re.findall(r'\.([a-zA-Z0-9]+) = ([^,{}]+)',raw)
    fields=dict(pairs)
    need(len(fields)==len(pairs),'duplicate Health fields')
    keys={'capacity':'batteryLevel','status':'batteryStatus','health':'batteryHealth','present':'batteryPresent',
        'temp':'batteryTemperature','voltage_now':'batteryVoltage','current_now':'batteryCurrent',
        'charge_counter':'batteryChargeCounter','cycle_count':'batteryCycleCount','charge_full':'batteryFullCharge',
        'charge_full_design':'batteryFullChargeDesignCapacityUah','technology':'batteryTechnology'}
    need(keys.keys()==rec.keys(),'source coverage')
    for key,name in keys.items():
        value=rec[key]
        if key in ('status','health'):value=value.upper()
        if key=='voltage_now':value=str(int(value)//1000)
        if key=='technology':value='"'+value+'"'
        need(fields.get(name)==value,key)
    need([fields[x] for x in ['chargerAcOnline','chargerUsbOnline','chargerWirelessOnline']]==list('010'),'power routing')
    need(fields['batteryCapacityLevel']=='UNSUPPORTED' and fields['batteryChargeTimeToFullNowSeconds']=='-1','optional fields')
    need(0<int(rec['capacity'])<=100 and 0<int(rec['temp'])<350 and 3000000<=int(rec['voltage_now'])<5000000,'range')
    exact(s,'level: '+rec['capacity']+' voltage: '+fields['batteryVoltage']+' temp: '+rec['temp'],
          'charge counter: '+rec['charge_counter'],'cycle count: '+rec['cycle_count'],'Full charge: '+rec['charge_full'],
          'status: 5 health: 2 present: 1')
    return dict(capacity=int(rec['capacity']),millivolts=int(fields['batteryVoltage']),temp_deci_c=int(rec['temp']),
                charging='usb',fields_equal=12)
def run(s,tag):
    process(s)
    request=tag.startswith('first')
    mode='full' if request else re.sub(r'\d+$','',tag)
    ident=one(s,r'^run=(mbl-health\.\w+)$')
    repeated(s,'failed=0','display=4','gnss=MainPID=12840|NRestarts=0|ActiveState=active|',
             'droid_hal=MainPID=1417|NRestarts=0|ActiveState=active|')
    exact(s,'scope='+mode+'|cpu=0|net=lo|private_proc=1|real_binder=0|control_sockets=0|alarm_node=0|kmsg=0',
          'view.sh: OK','health.sh: OK','private_registration=present','isolated_health=complete|mode='+mode,
          'system/bin/hwservicemanager: OK','system/bin/lshal: OK',SERVICE[1:]+': OK',
          'vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so: OK',
          'vendor/etc/vintf/manifest/android.hardware.health@2.1.xml: OK','apex/com.android.runtime/bin/linker64: OK',
          'android_uid=1000|sdk=32','CapEff:\t0000000000000000','CapBnd:\t0000000000000000','NoNewPrivs:\t1',
          'cleanup=0','/run/'+ident+'/lab/root/apex/com.android.vndk.v32/lib64/libbase.so: OK',
          '/run/'+ident+'/lab/root/linkerconfig/ld.config.txt: OK')
    need(s.splitlines()[-1].startswith('phone_probe_exit=0|log=health-'+tag+'-'),'exit')
    for what in ['battery_begin','battery_end']:need(int(one(s,'^'+what+r'=(\d+)$'))<350,'battery admission')
    l=re.findall(r'^live=(\w+)\|node=(\w+:\w+)\|mount=(\d+)\|ino=\d+$',s,re.M)
    p=re.findall(r'^private=(\w+)\|node=(\w+:\w+)\|mount=(\d+)\|ino=\d+$',s,re.M)
    need(len(l)==6 and l[:3]==l[3:] and len(p)==3,'node identity')
    need([x[0] for x in p]==[x[0] for x in l[:3]]==['binder','hwbinder','vndbinder'],'binder names')
    need(len({x[1] for x in l+p})==6 and len({x[2] for x in l+p})==2 and p[0][2]!=l[0][2]
         and len({x[2] for x in p})==1 and len({x[2] for x in l})==1,'binder collision')
    actors=re.findall(r'^actor=(\S+)\|pid=(\d+)\|uid=1000\|caps=0\|nnp=1$',s,re.M)
    need(len(actors)==5 and actors[1:3]==actors[3:] and actors[0]==actors[1] and
         actors[1][0]==MANAGER and actors[2][0]==SERVICE and actors[1][1]!=actors[2][1],'process identity')
    fds=re.findall(r'^bound=(\d+)\|hwbinder=(\w+:\w+)\|rss=(\d+)$',s,re.M)
    need([(pid,dev) for pid,dev,_ in fds]==[(pid,p[1][1]) for _,pid in actors[1:]],'private descriptors')
    supplies=re.findall(r'^supply=(.+?)\|type=(\w+)\|ro=1\|dst=(.*)$',s,re.M)
    need(supplies==[(k,t,'battery' if t=='Battery' and mode=='named' else k) for k,t in [
        ('qcom-battmgr-bat','Battery'),('qcom-battmgr-usb','USB'),('qcom-battmgr-wls','Wireless'),
        ('ucsi-source-psy-pmic_glink.ucsi.01','USB')]],'read-only supplies')
    poll=re.findall(r'^list=(\w+)\|tick=([\d.]+)\|interfaces=([02])\|status=(\d+)\|wait=(\w+)$',s,re.M)
    need(all(x[3]=='72' for x in poll) and s.count('no information for PID')==2,'documented listing limitation')
    need([x[0] for x in poll]=={'full':['initial','before2','before3','before4','before5','final'],
         'deferred':['initial','before2','restored','final'],'named':['initial','final']}[mode],'poll order')
    need([x[2] for x in poll]==['0']*(len(poll)-2)+['2','2'],'pending to registered')
    need(all(x[4]=='__arm64_sys_nanosleep' for x in poll[:-2]),'pre-registration wait')
    repeated(s,IFACE,IFACE.replace('2.1','2.0'))
    launch=float(one(s,r'^launch_uptime=([\d.]+)$'))
    early=[round(float(x[1])-launch,2) for x in poll]
    need(0<early[0] and all(a<b for a,b in zip(early,early[1:])),'clock')
    if mode=='deferred':
        alias=float(one(s,r'^late_alias=battery\|source=real\|t=([\d.]+)$'))
        need(float(poll[1][1])<=alias<float(poll[2][1]),'alias order')
    else:need('late_alias=' not in s,'late alias')
    if mode=='full':need(4<early[-3]<5<early[-2]<7,'normal timing')
    if mode=='named':need(early[0]<2,'named timing')
    if request:
        exact(s,'health-private.rc: OK','probe_before=128|absent=1|property_socket=absent|requested='+IFACE,
              'manual_dispatch=1|source=health-private.rc|class_start=0|init=0','requests_before_response=1',
              'queries_after_registration=2|new_interface_start=0')
        need(s.count('Unable to set property "ctl.interface_start"')==1 and
             'to "'+IFACE+'": connection failed; errno=2' in s,'private request')
        need(float(one(s,r'^lookup_start=([\d.]+)$'))<launch<float(one(s,r'^lookup_end=([\d.]+)$')),'request timing')
    else:need('manual_dispatch=' not in s and '"ctl.interface_start"' not in s,'unexpected request')
    data=[]
    for label in ['first','second']:
        when,section=one(s,r'(?s)^sample_at='+label+r'\|t=([\d.]+)\n(.*?)^query='+label+r'\|exit=0$')
        need(float(when)>=float(poll[-2 if label=='first' else -1][1]),'call before registration')
        data.append(sample(section))
    return dict(tag=tag,run=ident,mode=mode,request_before_start=request,
                last_absent_seconds=early[-3] if len(early)>2 else None,first_observed_seconds=early[-2],
                queries=data,max_process_rss_kib=max(int(x[2]) for x in fds))
def audit(d):
    records=[]
    for tag in ['full3','deferred2','named1','full4','first2','first3']:
        f,=d.glob('health-'+tag+'-*.log')
        s=f.read_text()
        need(s.endswith('phone_probe_exit=0|log='+f.name+'\n'),f)
        payload,wrapper=render() if tag.startswith('first') else produce(re.sub(r'\d+$','',tag))
        need(sha(payload)==(START if tag.startswith('first') else PRIVATE) and payload==(d/(tag+'.tar')).read_bytes(),'bundle')
        need(wrapper==(d/(tag+'.sh')).read_text(),'invocation')
        records.append(run(s,tag))
    need(len({x['run'] for x in records})==6,'duplicate trial')
    samples=records[-1]
    negatives=['process=lipstick','boot='+BOOT,'live=hwbinder','private=binder','bound=','actor=/vendor','cpu=0','NRestarts=0',
        'caps=0','control_sockets=0','alarm_node=0','kmsg=0','scope=full','ro=1','query=first','list=before3','interfaces=2',
        'private_registration=present','property_socket=absent','manual_dispatch=1','new_interface_start=0',
        'power_ref=qcom-battmgr-usb','qti.so: OK','CapBnd:','charge counter:','reference=temp','batteryVoltage = 4382',
        'batteryCycleCount =','batteryTechnology =','chargerUsbOnline = 1','status=72','cleanup=0','phone_probe_exit=0']
    for key in negatives:
        need(key in s,key)
        try:run(s.replace(key,'MISSING',1),samples['tag'])
        except (ValueError,KeyError):continue
        raise ValueError('unchanged verdict '+key)
    return dict(boot=BOOT,observations=records,negative_cases=len(negatives),registration_trials=6,successful_health_queries=12,
       metadata_list_status=72,production_activated=False,physical_change=False,control_socket_present=False,gnss_tested=False,
       automatic_dispatch_tested=False,private_dispatches=2,host_binder_unchanged=True)
if __name__=='__main__':print(json.dumps(audit(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
