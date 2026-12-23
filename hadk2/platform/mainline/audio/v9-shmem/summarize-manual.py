#!/usr/bin/env python3
"""Describe only this boot's diagnostic runs; do not assign unlabeled sounds a verdict."""
from pathlib import Path
from collections import Counter
import json, re, sys
s=Path(sys.argv[1]).read_text()
def fields(line):
    return dict(p.split('=',1) for p in line.split('|') if '=' in p)
boot=re.search(r'(?m)^boot=([0-9a-f-]{36})$',s)[1]
journal,rest=s.split('diagnostic_journal_end\n',1)
log,kern=rest.split('diagnostic_feedback_end\n',1)
sessions={}
for line in journal.splitlines():
    m=re.match(r'^\[\s*([\d.]+)\].*?audio_diagnostic_(\w+)=([^|]+)\|(.+)$',line)
    if not m:continue
    t,group,event,detail=m.groups()
    f=fields(detail)
    run=f.get('run')
    if not run:continue
    if group=='playback' and event=='start':
        sessions.setdefault(run,dict(id=run,starts=[],markers=[],segments=[],feedback=[],complete=False))
        sessions[run]['starts'].append(dict(uptime=float(t),stage=f.get('phase'),slider=f.get('volume')))
    if run not in sessions:continue
    if group=='playback' and event=='finished':
        sessions[run]['end_uptime']=float(t)
    if group=='event' and event=='hearing':
        sessions[run]['markers'].append(dict(uptime=float(t),mark=detail.split('|')[1],
                                            **{k:v for k,v in f.items() if k!='run'}))
for line in log.splitlines():
    a=line.split('\t',4)
    if len(a)!=5 or a[1] not in sessions:continue
    ts,run,action,kind,detail=a
    session=sessions[run]
    session['kind']=kind
    if action=='start':session['utc']=ts
    if action=='segment':session['segments'].append(fields(detail))
    if action=='finish':session['complete']=detail.startswith('播放完成')
    if action=='hearing':session['feedback'].append(detail.split('|')[0])
amps=[]
for t,addr,gen in re.findall(r'(?m)^\[\s*([\d.]+)\].*aw88261 (0-003[45]): marble_v9_start=ready\|generation=(\d+)',kern):
    amps.append(dict(uptime=float(t),amp=addr,generation=int(gen)))
for run in sessions.values():
    start=run['starts'][0]['uptime']
    stop=run.get('end_uptime',float('inf'))
    run['new_amp_ready_during_run']=[a for a in amps if start<=a['uptime']<=stop]
    run['marks_by_type']=dict(Counter(m['mark'] for m in run['markers']))
    run['marker_counts_match']=run['marks_by_type']==dict(Counter(run['feedback']))
    run['segments_observed']=[int(v['index']) for v in run['segments'] if int(v['index'])>=0]
    run['all_channel_segments']=run.get('kind')=='channels' and run['segments_observed']==list(range(6))
    run['has_noise_label']='noise' in run['feedback'] or 'noise' in run['marks_by_type']
out=dict(boot_id=boot,run_count=len(sessions),sessions=list(sessions.values()),
         caveat='User markers have response delay. Neither an unlabeled run nor successful DSP commands establish acoustic quality.')
print(json.dumps(out,ensure_ascii=False,indent=2))
