#!/usr/bin/env python3
"""Evaluate the seven-input boot check's current Android trace, without accepting
the older trace that counted the init script as an anonymous shell."""
from pathlib import Path
import re,runpy

legacy=runpy.run_path(str(Path(__file__).with_name('health.py')))
require=legacy['require']
DAEMONS=('logd','servicemanager','hwservicemanager','vndservicemanager')
ATTR='1000:1000:700'
def parse(pattern,line):
    match=re.fullmatch(pattern,line)
    require(match is not None,'missing or malformed '+pattern)
    return match.groups()

def evaluate(data,expected,host):
    # The existing parser validates every regular field and its order. Keep
    # extra rows strictly between the last unit and the children record.
    lines=iter(data.splitlines())
    standard=[];windows=[]
    for line in lines:
        require(not line.startswith(('core=','pending=','init_start=')),'misplaced process evidence')
        standard.append(line)
        if not line.startswith('unit='+legacy['EXTERNAL'][-1]+'|'):continue
        core={}
        for name in DAEMONS:
            pid,parent,started,sched,svc=parse('core='+name+r'\|pid=([1-9]\d*)\|job=([1-9]\d*):([1-9]\d*):([A-Z])\|state=(\w+)',next(lines,''))
            require(int(pid)>1 and parent=='1' and int(pid) not in core,'invalid manager pid')
            core[int(pid)]=(name,int(started),sched in ('S','R') and svc=='running')
        row=next(lines,'')
        jobs={}
        while row.startswith('pending='):
            role,pid,parent,tick=parse(r'pending=(post-data|bootctl)\|pid=([1-9]\d*)\|parent_start=([1-9]\d*):([1-9]\d*)',row)
            pid,parent,tick=map(int,(pid,parent,tick))
            require(pid>1 and pid not in core and pid not in jobs and parent!=pid,'duplicate job')
            require(role!='post-data' or parent==1,'script not owned by init')
            jobs[pid]=(role,parent,tick)
            row=next(lines,'')
        for role,parent,tick in jobs.values():
            if parent in jobs:require(role=='bootctl' and jobs[parent][0]=='post-data' and jobs[parent][2]<=tick,'child order')
        start,dev,storage,marker,vendor,system,apex=parse(
            r'init_start=([1-9]\d*)\|roots=([1-9]\d*):([1-9]\d*)\|marker=(absent|present)\|vendor=(absent|\d+:\d+:[0-7]+)\|system=(absent|\d+:\d+:[0-7]+)\|apex=(\w*)',row)
        row=next(lines,'')
        count,directory=parse(r'children=(\d+)\|after_post_data=(yes|no)',row)
        standard.append(row)
        require(int(count)==len(jobs) and (directory=='yes')==(vendor==ATTR),'contradictory post-data state')
        require(dev!=storage and all(tick>=int(start) for _,tick,_ in core.values()) and
                all(tick>=int(start) for _,_,tick in jobs.values()),'namespace or start time')
        windows.append((start,dev,storage,marker,vendor,system,apex,core,jobs))
    require(len(windows)==4,'four init windows required')
    output=legacy['evaluate']('\n'.join(standard),expected,host)
    outer=parse(r'android=[1-9]\d*\|start=([1-9]\d*)\|state=RUNNING',standard[1])[0]
    require(all(w[0]==outer and w[1:3]==windows[0][1:3] for w in windows),'different container or mounts')
    flags=output['checks']
    flags['core_processes_stable']=all(w[7]==windows[0][7] and all(v[2] for v in w[7].values()) for w in windows)
    flags['firmware_handoff']=all(w[3]=='absent' and w[6]=='ready' for w in windows)
    flags['both_post_data_paths']=all(w[4]==w[5]==ATTR for w in windows)
    for line in standard:
        if line.startswith('unit='):
            service,state,pid=parse(r'unit=([^|]+)\|state=(\w*)\|pid=(\d*)',line)
            if state=='running':require(pid.isdigit() and int(pid)>1 and int(pid) not in windows[0][7],'not a provider process')
            if not state:require(not pid,'PID without a service')
    output.update(ready=all(flags.values()),pending=[k for k,v in flags.items() if not v],
        init_start_ticks=int(outer),markers_present=sum(w[3]=='present' for w in windows),
        pending_jobs=[len(w[8]) for w in windows],
        post_data_chains=[[[p,w[8][p][2],q,tick] for q,(label,p,tick) in w[8].items()
                          if label=='bootctl' and p in w[8]] for w in windows])
    return output
