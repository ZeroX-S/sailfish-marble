#!/usr/bin/env python3
"""Pair two complete media births and shutdowns with the two user reports.

Only ftrace timestamps are subtracted from one another. The App, kernel
journal and trace can have clock offsets, so verify sequence, generation and
uniqueness before associating runs. The stop SYSINT read is a latched value.
"""
from pathlib import Path
import json,re,sys,statistics
root=Path(sys.argv[1])
def require(ok,why):
    if not ok:raise ValueError(why)
def read(path):return (root/path).read_text()
def median(v):return round(statistics.median(v),3)
def ms(a,b):return round((b-a)*1000,3)
def ts(events,prefix):
    return [t for t,f in events if f.startswith(prefix)]
def one(events,prefix):
    result=ts(events,prefix)
    require(len(result)==1,prefix)
    return result[0]

log=read('starts.log')
header,body=log.split('trace_begin\n')
trace,footer=body.split('trace_end\n')
entries,written,cpus=map(int,re.search(r'entries-in-buffer/entries-written: (\d+)/(\d+)\s+#P:(\d+)',trace).groups())
require(entries==written and cpus==8 and footer.endswith('cleanup=0\n'),'collection or cleanup')
for label in ('overrun','commit overrun','dropped events'):
    require(re.findall('(?m)^'+label+': (\\d+)$',footer)==['0']*cpus,'loss: '+label)
require('scoped=1/function' in read('obs-begin.log') and read('obs-end.log').startswith('global=0/nop') and 'scoped=' not in read('obs-end.log'),'isolation')
events=[(float(t),e) for t,e in re.findall(r'(?m)^.*? (\d+\.\d+): (.+)$',trace)]
require(entries==len(events) and events[0][1].endswith('observe_start') and events[-1][1].endswith('observe_end'),'headers/markers')
require(all(x[0]<=y[0] for x,y in zip(events,events[1:])), 'timestamp order')
runs=json.loads(read('runs.json'))
marks=json.loads(read('marks.json'))
require('boot='+runs['boot_id']+'|' in header and marks['boot_id']==runs['boot_id'],'boot')
runs=[r for r in runs['sessions'] if events[0][0] < r['starts'][0]['uptime'] < events[-1][0]]
require(len(runs)==2 and [x['id'][:8] for x in runs]==['a8ffe891','0396db2b'],'wrong runs')
positions=[i for i,(t,v) in enumerate(events) if v.startswith('q6apm_dai_open ')]
require(len(positions)==2 and positions[0]==1,'number of opens')
report=[]
tables=[]
for i,r in enumerate(runs):
    start=r['starts'][0]['uptime']
    end=r['end_uptime']
    window=events[positions[i]:(positions[1] if i==0 else -1)]
    require(r['complete'] and r['all_channel_segments'] and r['kind']=='channels' and r['starts'][0]['slider']=='50','test conditions')
    require(r['feedback']==[a['mark'] for a in r['markers']] and len(r['feedback'])==5*i,'app marker matching')
    require(all(a['pcm']=='state: RUNNING' and a['vibration']=='0' and a['app_volume']=='50' for a in r['markers']),'marker state')
    require([a['generation'] for a in r['new_amp_ready_during_run']]==[7+2*i]*2,'generation')
    require(0 < window[0][0]-start < 0.25 and 4 < window[-1][0]-end < 6,'association')
    require(not ts(window,'snd_pcm_stop_xrun ') and not ts(window,'aw88261_volume_set '),'xrun or mixer write')
    require(len(ts(window,'q6apm_dai_open '))==len(ts(window,'q6apm_dai_close '))==1,'open/close')
    be=one(window,'q6apm_graph_start <-q6apm_lpass_dai_trigger')
    tx=ts(window,'q6apm_write_async ')
    trigger,stop=ts(window,'q6apm_dai_trigger ')
    require(len(tx)>2 and be<trigger<=tx[0]<tx[-1]<stop,'FE order')
    records=[]
    for t,event in window:
        if not event.startswith('regmap_'): continue
        f=re.fullmatch('regmap_reg_(read|write): (0-003[45]) reg=([a-f0-9]+) val=([a-f0-9]+)',event)
        require(f is not None, event)
        action,dev,reg,val=f.groups()
        records.append((action,dev,int(reg,16),int(val,16),t))
    tables.append([op[:4] for op in records])
    channels={}
    for addr in ('0-0034','0-0035'):
        def ops(action,reg):return [(v,t) for a,d,k,v,t in records if d==addr and a==action and k==reg]
        def vals(action,reg):return [v for v,t in ops(action,reg)]
        sysst=ops('read',1)
        irq=ops('read',2)
        gain=ops('write',5)
        require(len(irq)==4 and sysst[0][0]&0x11==0x11 and sysst[-1][0]&0x311==0x311,'power checks')
        require(irq[0][0]==0x395 and irq[1][0]==irq[3][0]==0 and irq[1][1]<tx[0]<stop<irq[2][1], 'clear-on-read sequence')
        mute=next(t for v,t in gain if not v&0x10)
        last_gain,last_gain_time=[w for w in gain if w[1]<tx[0]][-1]
        require(last_gain==0x5a9 and vals('write',3).count(65535)==1 and sysst[-1][1]<mute<last_gain_time<irq[0][1],'unmute or ramp')
        flags=irq[2][0]
        channels[addr]={'sysst':[hex(v) for v,t in sysst],'startup_sysint':[hex(v) for v,t in irq[:2]],'shutdown_sysint':[hex(v) for v,t in irq[2:]],
            'latched_flags':[k for n,k in [(15,'OVP2I'),(14,'UVLI'),(13,'ADPI'),(11,'BSTOCI'),(10,'OVPI'),(9,'BSTI'),(8,'SWI'),(7,'CLIPI'),(5,'NOCLKI'),(4,'CLKI'),(3,'OCDI'),(2,'CLIP_PREI'),(1,'OTHI'),(0,'PLLI')] if flags&(1<<n)],
            'last_gain_reg':hex(last_gain),'ramp_end_to_first_submit_ms':ms(last_gain_time,tx[0]),'unmute_to_first_submit_ms':ms(mute,tx[0]),
            'stop_read_s':irq[2][1],'stop_read_after_fe_stop_entry_ms':ms(stop,irq[2][1]),'startup_mask_s':ops('write',3)[1][1],
            'sysctrl_before_unmute':hex([v for v,t in ops('write',4) if t<tx[0]][-1]),
            'i2s_at_setup':{hex(j):hex(vals('write',j)[0]) for j in (6,7,8)}}
    intervals=[ms(a,b) for a,b in zip(tx[1:],tx[2:])]
    report.append(dict(id=r['id'],utc=r['utc'],reported_clean=(i==0),app_markers=next(e for e in marks['comparisons'] if e['run_id']==r['id'])['points'],
        events=len(window),reg_events=len(records),submit_entries=len(tx),first_submit_s=tx[0],last_submit_s=tx[-1],
        steady_queue_spacing_ms=[min(intervals),median(intervals),max(intervals)],be_start_to_first_submit_ms=ms(be,tx[0]),
        open_s=window[0][0],close_entry_s=one(window,'q6apm_dai_close '),channels=channels))
require(len(tables[0])==len(tables[1]),'trace lengths')
diff=[dict(index=i,clear=a,noise=b) for i,(a,b) in enumerate(zip(*tables)) if a!=b]
require(len(diff)==1 and diff[0]['clear']==('read','0-0034',2,0) and diff[0]['noise']==('read','0-0034',2,0x184),'unexpected divergence')
out=dict(boot_id=marks['boot_id'],events=entries,zero_drops=True,cleanup=True,
    between_app_runs_s=round(runs[1]['starts'][0]['uptime']-runs[0]['end_uptime'],6),
    close_entry_to_reopen_s=round(report[1]['open_s']-report[0]['close_entry_s'],6),
    user_feedback='第一轮正常，第二轮有沙沙声',register_differences=diff,runs=report,
    limits='Selected reads/writes only. No PCM, microphones or extra hardware reads. Stop flags may have latched at any time since startup clear, including the stop transition. Tracing can change timing.')
print(json.dumps(out,indent=2,ensure_ascii=False))
