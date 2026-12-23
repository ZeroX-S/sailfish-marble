#!/usr/bin/env python3
"""Match submitted and retired KGSL timestamps within numerical trace phases.
Only replay recorded trials. A correct pixel alone cannot pass the gate.
"""
from collections import Counter
from pathlib import Path
import re,json,sys,hashlib
def require(ok,msg):
    if not ok:raise ValueError(msg)
def once(text,expression):
    hits=re.findall(expression,text,re.M)
    require(len(hits)==1,expression)
    return hits[0]
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def metrics(text):
    boot,run=once(text,r'^boot=([0-9a-f-]+)\|run=(marble-gpu[.][a-zA-Z0-9]+)\|display=4$')
    require('trace_done=1|boot='+boot in text and text.count('trace_loss=0\n')==1,'incomplete trace')
    require('cleanup=0|instance_present=no|bl_power=4' in text,'unclean device')
    require('phone_probe_exit=0' in text and 'phone_probe_exit=0|' in text,'transport failure')
    require(not re.search(r'test_failure=|[Ff]ailed|FATAL|segmentation fault|QML Error|binding loop',text),'runtime error')
    require('checkpoint=start|' in text and 'checkpoint=stop|' in text,'missing checkpoint')
    for name in ('start','stop'):
        counters=once(text,rf'^{name}[|]faults=(.+)[|]pages=(.+)$')
        require([int(a) for c in counters for a in c.split()]==[0]*15,'fault counters')
        require(once(text,rf'^checkpoint={name}[|].*?[|]state=([^|]+)[|]')=='suspended','runtime PM state')
    phases={};name=None;before=0.0
    for line in text.splitlines():
        m=re.fullmatch(r'([0-9]+[.][0-9]+) (.*)',line)
        if not m:continue
        ts=float(m[1]);line=m[2]
        if line.startswith('user='):continue
        require(ts>=before,'trace time reversal');before=ts
        if line.startswith('phase='):
            name=line.split('=',1)[1]
            require(name not in phases,'duplicate phase')
            phases[name]=[]
        else:
            require(name is not None,line)
            parts=line.split()
            values=dict(x.rstrip(',').split('=',1) for x in parts[1:] if '=' in x)
            phases[name].append((ts,parts[0],values))
    require(list(phases)[0]=='idle' and list(phases)[-1]=='done','trace markers')
    require(not phases.pop('idle') and not phases.pop('done'),'other renderer active')
    stats={}
    for name,rows in phases.items():
        def records(t):return [v for ts,kind,v in rows if kind==t]
        def matched(t):return Counter((v['ctx'],v['ts']) for v in records(t))
        submitted=matched('adreno_cmdbatch_submitted')
        require(submitted==matched('kgsl_issueibcmds'),name+' issue count')
        require(not(submitted-matched('adreno_cmdbatch_retired')),name+' unfinished')
        require(all(v['result']=='0' for v in records('kgsl_issueibcmds')),name+' submit error')
        require(all(v['recovery']=='none' for v in records('adreno_cmdbatch_retired')),name+' recovery')
        made=Counter(v['ctx'] for v in records('kgsl_context_create'))
        dropped=Counter(v['ctx'] for v in records('kgsl_context_destroy'))
        require(made==dropped and all(k[0] in made for k in submitted),name+' context leak or foreign draw')
        irq=records('kgsl_gen7_irq_status')
        ahb=sum('AHBERROR' in v['status'].split('|') for v in irq)
        powers=Counter(v['state'] for v in records('kgsl_pwr_set_state'))
        require(powers['ACTIVE']==powers['SLUMBER'],name+' power cycle incomplete')
        if name not in ('reference','rest'):
            require(text.count('test='+name+'|rc=0\n')==1,name+' program failed')
        if submitted:require(len(irq)>0 and powers['ACTIVE']>0,name+' missing GPU activity')
        stats[name]=dict(submitted=sum(submitted.values()),ibs=sum(int(v['numibs']) for v in records('kgsl_issueibcmds')),
                         powerups=powers['ACTIVE'],ahb=ahb,irq=len(irq),created=sum(made.values()))
    return dict(boot=boot,run=run,phases=stats)
def check_pixels(text,kind):
    rows=re.findall(r'^commit=(\d+)[|]size=(\d+)x(\d+)[|]stride=(\d+)[|]format=(\d+)[|]mismatched=(\d+)$',text,re.M)
    expected=[(1080,2400)]*8 if kind=='qt' else [(128,192)]+[(1080,2400)]*3+[(320,240)]*2+[(1080,2400)]*2
    require(len(rows)==len(expected),'no complete frame sequence')
    for i,row in enumerate(rows):
        index,w,h,stride,fmt,err=map(int,row)
        require(i==index and (w,h)==expected[i] and stride>=w*4 and fmt in (0,1) and not err,row)
    count=sum(w*h for w,h in expected)
    require(text.count(f'private_wayland=pass|commits=8|releases=8|callbacks=8|pixels={count}|mismatched=0')==1,'buffer callbacks')
    if kind=='qt':
        require('qt_sequence=pass|states=8' in text and 'version=5.6.3|qpa=wayland' in text,'Qt QPA')
        require(re.findall(r'^qt_swapped=([0-7])[|]width=1080[|]height=2400$',text,re.M)==list('01234567'),'Qt swaps')
    require('Turnip Adreno (TM) 725' in text and 'zink Vulkan' in text,'renderer fallback')
    return count
def capture(d,name):
    text=(d/(name+'.log')).read_text()
    m=metrics(text)
    if name in ('wayland2','qml01'):
        kind='qt' if name=='qml01' else 'egl'
        m['pixels']=check_pixels(text,kind)
        require(len(m['phases'])==1 and all(p['submitted'] and not p['ahb'] for p in m['phases'].values()),name)
    else:
        for block in text.split('case=')[1:]:
            mode=block.split('|')[0]
            n={'empty':0,'warm':4,'cold':3,'finish':4}[mode]
            values=re.findall(r'^pixel=(\d+)[|]rgba=(\d+),64,128,255$',block,re.M)
            require(values==[(str(i),str(255*(i%2))) for i in range(1,n+1)],mode)
        if name=='dual02':
            require(text.count('renderer=Adreno (TM) 730|egl=1.5')==4 and text.count('case=')==8,'vendor contrast')
        if name in ('paired01','raw01'):
            require(text.count('case=')==text.count('725 (MESA_TURNIP))|egl=1.5'),'not Turnip')
        require(text.count('case=')==sum(a not in ('reference','rest') for a in m['phases']),name)
    return m
def grouped(m):
    totals={}
    for tag,v in m['phases'].items():
        prefix=tag.split('-')[0]
        if prefix not in totals:totals[prefix]=Counter()
        totals[prefix].update(v)
    return {k:dict(v) for k,v in totals.items()}
def summary(d):
    logs=['dual02','paired01','raw01','wayland2','qml01']
    data={n:capture(d,n) for n in logs}
    require(len({r['boot'] for r in data.values()})==1 and len({r['run'] for r in data.values()})==5,'mixed or duplicated trials')
    groups={n:grouped(v) for n,v in data.items()}
    require(groups['dual02']['vendor']['ahb']==groups['dual02']['vendor']['submitted']==11,'vendor')
    require(groups['dual02']['mesa']['ahb']>0,'historical Mesa stack')
    for kind in ('reference','br'):
        require(groups['paired01'][kind]['submitted']==27 and groups['paired01'][kind]['ahb']>0,kind)
    require(groups['raw01']['raw']['submitted']==27 and groups['raw01']['raw']['ahb']==0 and groups['raw01']['reference']['ahb']>0,'reversal')
    require(sha(d/'reference.so')=='a2ff1777f33dcf059d5a69922df2d473956c2bd13c64213e7f7c28177a894dd9','baseline ICD')
    require(sha(d/'br.so')=='38c012493c6565dbf52ee0bf3a24d381f304a970e11b6263482566f941bf2c64','single guard')
    require(sha(d/'raw.so')=='316c6293b32030637cd705b8ac7e9ad8b64841b3fa946392b35f7291232423f6','combined guard')
    for key,filename in [('paired01','paired.tar'),('raw01','raw.tar'),('wayland2','window.tar'),('qml01','qt.tar')]:
        text=(d/(key+'.log')).read_text()
        require(sha(d/filename) in (d/(key+'.sh')).read_text(),key+' input')
        for tag,hashes in re.findall(r'^icd=(\w+)\|sha=([a-f0-9]{64})$',text,re.M):
            label=tag if tag in ('reference','br') else 'raw'
            require(hashes==sha(d/(label+'.so')),label)
    journal={}
    for key in logs:
        lines=(d/(key+'-post.log')).read_text()
        require(once(lines,'^boot=(.+)$')==once(lines,'^end=(.+)$')==data[key]['boot'],key)
        journal[key]=re.findall(r'^\[.*?\].*?CP_RL_ERROR_DETAILS_0:(0x[0-9a-f]+) CP_RL_ERROR_DETAILS_1:(0x[0-9a-f]+)$',lines,re.M)
    start=journal['dual02'];pair=journal['paired01']
    require(start==pair[:len(start)],'log rotation')
    diff=Counter(pair[len(start):])
    require(set(diff)=={('0x10008e07','0x12144'),('0x10008e79','0x12144')},'offset change')
    require(journal['raw01']==journal['wayland2']==journal['qml01'],'new kernel warning in window test')
    return dict(groups=groups,trials=data,reactivated_stock_error=True,real_compositor_changed=False,
                corrected_private_wayland_pixels=data['wayland2']['pixels']+data['qml01']['pixels'],
                journal_delta={k[0]:v for k,v in diff.items()})
if __name__=='__main__':print(json.dumps(summary(Path(sys.argv[1])),indent=2,sort_keys=True))
