#!/usr/bin/env python3
"""A running LXC init and the property service alone don't prove a healthy boot."""
import re,sys,json,uuid
from pathlib import Path
BOOT='vendor.boot-hal-1-2'
IPA='vendor.ipacm'
HEALTH='health-hal-2-1'
EXTERNAL=['vendor.audio-hal','gnss_service','vendor.camera-provider-2-7','vendor.sensors-hal-2-1-multihal']
def require(condition,reason):
    if not condition:raise ValueError(reason)
def evaluate(data,expected,host):
    lines=iter(data.splitlines())
    def match(rule):
        found=re.fullmatch(rule,next(lines,''))
        require(found is not None,'missing or malformed '+rule)
        return found.groups()
    start,=match(r'boot=([0-9a-f-]+)')
    require(start==expected and str(uuid.UUID(start))==expected,'mixed startup')
    container=match(r'android=([1-9][0-9]*)\|start=([1-9][0-9]*)\|state=RUNNING')
    status=match(r'host=MainPID=([1-9][0-9]*)\|NRestarts=(\d+)\|ActiveState=(\w+)\|')
    require(status[0]==host,'different droid-hal-init process')
    begin,=match(r'from_epoch=([0-9]{10})')
    times=[];children=[];normal=True
    series={k:[] for k in [BOOT,IPA,HEALTH,*EXTERNAL]}
    for n in range(1,5):
        up,prop,mgr,logging=match(r'window='+str(n)+r'\|uptime=(\d+\.\d+)\|complete=([01]?)\|manager=(\w*)\|logging=(\w*)')
        normal=normal and (prop,mgr,logging)==('1','running','running')
        times.append(float(up))
        for k,rows in series.items():
            rows.append(match('unit='+re.escape(k)+r'\|state=(\w*)\|pid=(\d*)'))
        children.append(match(r'children=(\d+)\|after_post_data=(yes|no)'))
    end,=match(r'until_epoch=([0-9]{10})')
    prior,wait,errors,health=map(int,match(r'prior_lines=(\d+)\|boot_wait=(\d+)\|boot_error=(\d+)\|health_wait=(\d+)'))
    require(match(r'android=([1-9][0-9]*)\|start=([1-9][0-9]*)\|state=RUNNING')==container,'container restarted')
    require(match(r'host=MainPID=([1-9][0-9]*)\|NRestarts=(\d+)\|ActiveState=(\w+)\|')==status,'unit restarted')
    require(match(r'end=([0-9a-f-]+)')==(expected,) and not list(lines),'missing end')
    duration=times[-1]-times[0]
    require(12<=duration<23 and all(4<=b-a<9 for a,b in zip(times,times[1:])) and abs(int(end)-int(begin)-duration)<1.5,'window clock')
    def steady(key,states):
        values=series[key]
        return len(set(values))==1 and values[0][0] in states and (values[0][0]!='running' or values[0][1].isdigit())
    checks={
        'host_unit':status[1:]==('0','active'),
        'base_services':normal,
        'logs_cover_begin':0<prior<=1800,
        'post_data_returned':all(row==('0','yes') for row in children),
        'no_bootctl_retries':not wait and not errors and steady(BOOT,('','stopped')),
        'ipa_no_restarts':steady(IPA,('','stopped','running')),
        'health_no_waits':not health and steady(HEALTH,('','stopped','running')),
        'no_duplicate_providers':all(steady(k,('','stopped')) for k in EXTERNAL)}
    return dict(boot=expected,init_pid=int(container[0]),window_s=round(duration,3),boot_wait=wait,
        boot_errors=errors,health_wait=health,checks=checks,ready=all(checks.values()),
        pending=[k for k,v in checks.items() if not v])
def audit(d):
    data=(d/'post-android-health.log').read_text()
    current=(d/'post-current.log').read_text()
    host,=re.findall(r'^service=droid-hal-init\|MainPID=(\d+)\|NRestarts=0\|ActiveState=active\|$',current,re.M)
    boot,=re.findall('^boot=(.*)$',current,re.M)
    original=evaluate(data,boot,host)
    require(original['pending']==['post_data_returned','no_bootctl_retries','ipa_no_restarts','health_no_waits'],'missed a loop')
    require(original['boot_errors']==original['health_wait']==original['boot_wait']==14,'diagnostic counts')
    # Only for the offline predicate's positive/negative controls.
    fixture=re.sub(r'\|state=restarting\|pid=\d+',r'|state=|pid=',data)
    fixture=fixture.replace('children=1|after_post_data=no','children=0|after_post_data=yes')
    fixture=fixture.replace('=14|boot_error=14|health_wait=14','=0|boot_error=0|health_wait=0')
    require(evaluate(fixture,boot,host)['ready'],'offline positive control')
    tests=[('prior_lines=1491','prior_lines=0'),('window=3','window=4'),('state=RUNNING','state=STOPPED'),('complete=1','complete=0'),
           ('boot_wait=0','boot_wait=1'),('boot_error=0','boot_error=1'),('health_wait=0','health_wait=1'),
           ('children=0','children=1'),('after_post_data=yes','after_post_data=no'),('NRestarts=0','NRestarts=1'),
           ('start=1426','start=111'),('end='+boot,'end='+'0'*36),('from_epoch=1797640486','from_epoch=1797640480')]
    for unit in (BOOT,IPA,HEALTH,*EXTERNAL):
        tests.append(('unit='+unit+'|state=|pid=', 'unit='+unit+'|state=restarting|pid=42'))
    for token,new in tests:
        require(token in fixture,token)
        try:invalid=evaluate(fixture.replace(token,new,1),boot,host)
        except ValueError:continue
        require(not invalid['ready'],'false success '+token)
    return dict(measured=original,negative_cases=len(tests),positive_is_fixture=True)
if __name__=='__main__':print(json.dumps(audit(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
