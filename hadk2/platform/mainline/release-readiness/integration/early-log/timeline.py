#!/usr/bin/env python3
"""Line up two journal streams by the receive clock. A logged AHB event
is neither a unique failing GPU submit nor a causal trace of the display."""
from pathlib import Path
import re,sys,json,collections
from build import need,checked
from verify import one,exact,BOOT
SIGNAL='0x10008e07|0x12144'
OTHER='0x10008e79|0x12144'
def micros(stamp):
    sec,part=stamp.split('.')
    need(len(part)==6,'usec precision')
    return int(sec)*1000000+int(part)
def series(text):
    exact(text,'boot='+BOOT,'end='+BOOT)
    rows=re.findall(r'^\[\s*([0-9]+\.[0-9]{6})\] kgsl kgsl-3d0: CP: AHB bus error, CP_RL_ERROR_DETAILS_0:(0x[0-9a-f]+) CP_RL_ERROR_DETAILS_1:(0x[0-9a-f]+)$',text,re.M)
    need(len(rows)==sum(x.startswith('[') for x in text.splitlines()),'unclassified baseline')
    return [(micros(t),a+'|'+b) for t,a,b in rows],int(round(float(one(text,r'^uptime=([\d.]+)$'))*1e6))
def align(events,dual,baseline,cut):
    for t in (events,dual):exact(t,'boot='+BOOT,'end='+BOOT)
    observed=[(micros(t),regs) for t,regs in re.findall(r'^event=([\d.]+)\|(0x[\da-f]+\|0x[\da-f]+)$',events,re.M)]
    total=int(one(events,r'^scan=\d+\|first=[\d.]+\|last=[\d.]+\|ahb=(\d+)\|unclassified=0\|gpu_fault=\d+\|adc=\d+\|watchdog=\d+\|oops=\d+$'))
    need(len(observed)==total==events.count('event=') and observed[:len(baseline)]==baseline,'missing or altered baseline')
    raw=[(int(receipt),int(source),value) for receipt,source,value in re.findall(r'^row=k\|(\d+)\|(\d+)\|(AHB|other)$',dual,re.M)]
    states=[(int(receipt),state) for receipt,state in re.findall(r'^row=m\|(\d+)\|\|(ON|POWER_UP|DIM|OFF|POWER_DOWN|LPM_ON|LPM_OFF|UNDEF)$',dual,re.M)]
    for kind,rows in (('k',raw),('m',states)):
        n=one(dual,'^total='+kind+r'\|\d+\|(\d+)\|0$')
        need(len(rows)==int(n)==dual.count('row='+kind+'|'),'unclassified journal data')
        need(rows and [x[0] for x in rows]==sorted(x[0] for x in rows),'non-monotonic receipt order')
    need(len(raw)==len(observed) and all(b==q and (tag=='AHB')==(regs==SIGNAL)
            for (_,b,tag),(q,regs) in zip(raw,observed)),'kernel source mismatch')
    delta=raw[len(baseline):]
    need(delta and min(min(a,b) for a,b,k in delta)>cut,'not a fresh interval')
    groups=[]
    for n,(t,key) in enumerate(states):
        if t<=cut or key!='POWER_UP':continue
        later=states[n+1:]
        need(later and later[0][1]=='ON','resume sequence')
        end=next((u for u,v in later if v=='OFF'),None)
        need(end is not None and not any(v=='POWER_UP' and u<end for u,v in later),'incomplete display window')
        on=later[0][0]
        rows=[a for a,b,k in delta if t<=a<end]
        groups.append(dict(power_up_us=t,on_us=on,off_us=end,events=len(rows),
            first_relative_to_on_us=rows[0]-on if rows else None,last_relative_to_on_us=rows[-1]-on if rows else None))
    offsets=[a-b for a,b,_ in delta]
    return dict(boot=BOOT,prior_retained=len(baseline),cut_at_uptime_us=cut,retained=total,
        new_records=len(delta),new_register_pairs=dict(collections.Counter(r for _,r in observed[len(baseline):])),
        all_register_pairs=dict(collections.Counter(r for _,r in observed)),mce_transitions=len(states),
        receive_minus_source_us=[min(offsets),max(offsets)],windows=groups,
        with_errors=sum(x['events']>0 for x in groups),with_no_logged_errors=sum(x['events']==0 for x in groups),
        outside_windows=len(delta)-sum(x['events'] for x in groups),attributed_to_process=False,hardware_fix_proven=False)
def report(d):
    w=d.parent
    original=checked(w/'integration-20261219/post-gpu-events.log','fc1ba2f99fb21db9e575afbdf3bb4e7fcea4531bb8d009adf48ee44792941cde').decode()
    old=checked(w/'graphics-handoff-20261219/release2-kernel.log','6b99f05cf6ed3574f507dc743de94433ba28131258e16782a8bab4317ce23300').decode()
    events=checked(d/'kgsl-now-20261219-103553.log','b03ebec7857cc889a6f54aeef68b1d9c4ea19b03cfbb889b94929a0b7dd44d3d').decode()
    dual=checked(d/'kgsl-dual-20261219-103707.log','dbf5bc17ca75dd95e40f8de78319cbb6c19dcace9584298164e7c2b7b8e6653c').decode()
    exact(events,'compositor=14607|start=4401','renderer_maps=vendor:16|private:0','screen=4')
    initial,start=series(original);prior,cut=series(old)
    need(start<cut and len(initial)==178 and len(prior)==239 and prior[:178]==initial,'earlier observation')
    result=align(events,dual,prior,cut)
    need(result['all_register_pairs']=={SIGNAL:272,OTHER:10} and result['new_register_pairs']=={SIGNAL:43},'unexpected register pairs')
    need([x['events'] for x in result['windows']]==[10,10,10,3,0,10,0,0,0] and not result['outside_windows'],'time series')
    need(result['receive_minus_source_us']==[-68338,9022],'clock offset')
    attempts=0
    for raw,target in [(events,'event=28.228061'),(events,SIGNAL),(events,'unclassified=0'),(dual,'row=k|'),
        (dual,'|AHB'),(dual,'|other'),(dual,'row=m|'),(dual,'|POWER_UP'),(dual,'|OFF'),(dual,'total=k|'),(dual,'total=m|'),(dual,'end='+BOOT)]:
        broken=raw.replace(target,'removed',1)
        try:align(broken if raw is events else events,broken if raw is dual else dual,prior,cut)
        except ValueError:attempts+=1
        else:raise ValueError('missing evidence accepted '+target)
    result.update(initial_records=len(initial),previous_control_delta=len(prior)-len(initial),rejections=attempts)
    return result
if __name__=='__main__':print(json.dumps(report(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
