#!/usr/bin/env python3
"""Read-only evidence that MCE owns wake policy. Never claim a finger wake."""
import json,sys,re
from pathlib import Path
from layout import read_paths,regular,packaged_text,ETC
from receipts import need,exact,lines,BOOT,phone

TRACE='marble-wake-20261219-052101.log'
ID='5396e60ca3968d2333cd48807d266aececf96ee360198b3655a1594d87b09aa0'
MCE='/usr/libexec/marble-official/mce/mce'
CTRL='/sys/bus/spi/drivers/goodix-berlin-spi/spi0.0/power/wakeup'
SCALE='/etc/mce/92-marble-dt2w-scale.ini'
def extract(rows,key):
    matches=[r.split('=',1)[1] for r in rows if r.startswith(key+'=')]
    need(len(matches)==1,key)
    return matches[0]
def check(rows,t):
    need(rows[0]=='boot='+BOOT and rows[-1]=='end='+BOOT,'same phone')
    pid=extract(rows,'mce')
    need(pid.isdigit() and pid==extract(rows,'mce_final'),'MCE restart')
    exact(rows,'kernel=7.2.8','mapped=/usr/lib64/mce/modules/doubletap.so',
          'ConditionPathExists=!/etc/mce/91-marble-dt2w.ini','wakeup=enabled',
          'target_driver=/sys/bus/spi/drivers/goodix-berlin-spi','ControlPath='+CTRL,
          'display=s "off"','display_final=s "off"','touch=event2|Goodix Berlin Capacitive TouchScreen',
          'policy=/system/osso/dsm/doubletap/mode|value=v i 1',
          'policy=/system/osso/dsm/powerkey/actions_gesture4|value=v s "unblank"',
          'ir_node=absent','ir_spi_module=absent','dt2w_policy=enabled',
          'suspend_success=0','suspend_fail=0','wake_source=spi0.0|events=0|wakes=0')
    need(int(extract(rows,'capability_ev'),16)&0x1b==0x1b,'event capabilities')
    key=[int(x,16) for x in reversed(extract(rows,'capability_key').split())]
    need(len(key)>=3 and key[2]&(1<<15),'KEY_WAKEUP')
    checks=[s.split('  ',1) for s in rows if re.match(r'^[a-f0-9]{64}  /',s)]
    need(len(checks)==len(set(p for h,p in checks))==8,'measured files')
    for h,path in checks:
        need(h==regular(t,MCE if path==f'/proc/{pid}/exe' else path)[1],path)
    return int(pid)
def verify(d):
    need('marble-dt2w' in phone(d)['inactive'],'service')
    rows=lines(d/TRACE,ID)
    n,t,_=read_paths(d);pid=check(rows,t)
    k=ETC+'mce.service.d/99-marble-dt2w-scale.conf'
    payload=packaged_text(d,n,t,[SCALE,k,'/etc/mce/93-marble-memory.ini','/etc/mce/91-marble-dt2w.conf'])
    exact(payload[SCALE].splitlines(),'[EvdevTouchCoordinateScale]','Goodix_Berlin_Capacitive_TouchScreen=10')
    exact(payload[k].splitlines(),'BindReadOnlyPaths='+MCE+':/usr/sbin/mce')
    exact(payload['/etc/mce/91-marble-dt2w.conf'].splitlines(),'/system/osso/dsm/doubletap/mode=1',
          '/system/osso/dsm/powerkey/actions_gesture4=unblank')
    need(payload['/etc/mce/93-marble-memory.ini'].count(';doubletap;')==1,'memory package compatibility')
    src=d.parent/'adaptation-rc1-20261218/ref/mce-1.122.7'
    need(re.search(r'DBLTAP_ENABLE_ALWAYS\s*=\s*1,',(src/'modules/doubletap.h').read_text()),'mode mapping')
    need(re.search(r'GESTURE_DOUBLETAP\s*=\s*4,',(src/'evdev.h').read_text()),'gesture mapping')
    old=lines(d/'marble-dt2w-20261219-052025.log')
    for key in ('boot','end','mce','display','display_final','wake_source','suspend_success','touch'):
        need(extract(rows,key)==extract(old,key),key)
    tests=['wakeup=enabled','mce_final='+str(pid),'end='+BOOT,'ControlPath='+CTRL,
           'mapped=/usr/lib64/mce/modules/doubletap.so','policy=/system/osso/dsm/powerkey/actions_gesture4|value=v s "unblank"',
           'capability_key=400 0 0 8000 0 0',regular(t,MCE)[1]+'  /proc/'+str(pid)+'/exe']
    for item in tests:
        need(item in rows,item)
        try:check([line if line!=item else 'removed' for line in rows],t)
        except ValueError:continue
        raise ValueError('bad sample accepted')
    return dict(boot=BOOT,mce_pid=pid,driver='goodix-berlin-spi',mode=1,proximity_mode=False,action='unblank',
                sysfs=CTRL,wakeup='enabled',scale=10,display='off',observations=2,hash_checks=8,
                gesture_injection=False,service_inactive_by_condition=True,physical_wake_proven=False,
                deep_suspend_count=0,ir_node=False,ir_loaded=False,negative_tests=len(tests))
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
