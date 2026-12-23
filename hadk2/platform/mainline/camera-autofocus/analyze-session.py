#!/usr/bin/env python3
"""Report scan outcomes with resets and cancellations counted separately."""
from pathlib import Path
import re,sys,json,statistics
s=Path(sys.argv[1]).read_text()
active=None
scans=[]
streams=[]
fast=[]
for line in s.splitlines():
    m=re.fullmatch(r'([0-9.]+) marble_af=([a-z-]+)\|(.+)',line)
    if not m:continue
    stamp,action,detail=m.groups(); stamp=float(stamp)
    props=dict(x.split('=',1) for x in detail.split('|') if '=' in x)
    if action=='power':
        if props['state']=='streaming':
            assert not streams or 'end' in streams[-1]
            streams.append(dict(start=stamp))
        if props['state']=='idle':
            streams[-1]['end']=stamp
            if active:
                active.update(end=stamp,status='stream_closed')
                active=None
    elif action=='scan-start':
        if active:
            active.update(end=stamp,status='superseded',next_trigger_locked=props['locked']=='1')
        active=dict(id=int(props['scan']),stream=len(streams),start=stamp,
                    mode=int(props['mode']),locked=props['locked']=='1',
                    region=props['region'],seed=int(props['seed']),samples=[])
        scans.append(active)
    elif action=='sample':
        assert active and int(props['scan'])==active['id']
        active['samples'].append([int(props['dac']),float(props['contrast']),int(props['phase'])])
    elif action=='complete':
        assert active and int(props['scan'])==active['id']
        active.update(end=stamp,status='confirmed' if props['focused']=='1' else 'unconfirmed',
                      ms=int(props['ms']),dac=int(props['dac']),contrast=float(props['contrast']))
        first=active['samples'][0]
        if first[0]==active['dac'] and active['contrast']>0:
            active['initial_to_final_same_dac_ratio']=round(first[1]/active['contrast'],2)
        active=None
    elif action=='failed' and active:
        active.update(end=stamp,status='error',reason=props['reason']);active=None
    elif action=='locked':fast.append(int(props['scan']))
by_status={}
for scan in scans:by_status.setdefault(scan.get('status','pending'),[]).append(scan['id'])
positive=[x['ms'] for x in scans if x.get('status')=='confirmed']
summary=dict(boot=s.splitlines()[0],power_sessions=len(streams),power_closed=sum('end' in v for v in streams),
             scan_count=len(scans),status=by_status,confirmed_ms=positive,
             confirmed_median_ms=statistics.median(positive) if positive else None,
             existing_locks=fast,scans=scans)
print(json.dumps(summary,indent=2))
