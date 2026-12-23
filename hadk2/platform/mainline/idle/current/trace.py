"""Interpret only the six allowlisted callbacks. A buffer allocation is an attempt, not completion."""
import statistics,collections,sys,re,json
from pathlib import Path
from inputs import need,sha
from status_count import render
from latency import generate
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def count(d,label):
    text=(d/label).read_text()
    need(text.endswith('trace_loss=0\ncleanup=0|end='+BOOT+'|screen=4|carrier=1\n'),'incomplete trace')
    need(text.startswith('boot='+BOOT+'|run=marble-idle.'),'board')
    stats=re.findall(r'^point=(?:first|last)\|t=([\d.]+)\|rx=(\d+)\|tx=(\d+)\|drop=(\d+)\|rxerr=(\d+)\|txerr=(\d+)$',text,re.M)
    before,after=stats
    seconds=round(float(after[0])-float(before[0]),2)
    need(11.9<seconds<12.5,'duration')
    rx,tx,drop,rxerr,txerr=(int(y)-int(x) for x,y in zip(before[1:],after[1:],strict=True))
    need(not rxerr and not txerr and min(rx,tx,drop)>=0,'network counter')
    events=re.findall(r'^(\d+[.]\d{6}) ([0-7]) ([0-6])$',text,re.M)
    need(len(events)+6==len(text.splitlines()),'unexpected data')
    observed=[];active=None;start=0;sequence='';dur=[]
    for ts,cpu,kind in events:
        now=round(float(ts)*1e6)
        if kind=='1':
            need(active is None,'overlap')
            active=cpu;start=now;sequence=''
        elif kind=='0':
            need(active==cpu and now>=start,'timer')
            pair=re.fullmatch(r'23((?:64)*)23((?:64)*)',sequence)
            need(pair is not None,'status underflow or extra callbacks')
            observed.append([len(x)//2 for x in pair.groups()]);dur.append(now-start);active=None
        else:
            need(cpu==active and now>=start,'foreign event');sequence+=kind
    n=len(observed)
    need(n>650 and active is None and f'starts={n}|ends={n}|overlap=0|outside=0\n' in text,'timer balance')
    return observed,dict(source=sha(text.encode()),seconds=seconds,rounds=n,no_descriptor=observed.count([0,0]),
        ring_reads=n*2,allocation_attempts=sum(map(sum,observed)),peak_per_round=max(map(sum,observed)),
        median_us=statistics.median(dur),rx_packets=rx,tx_packets=tx,rx_dropped=drop,rx_errors=rxerr,tx_errors=txerr)
def idle(d):
    lines=(d/'wl1.log').read_text()
    need('bus=17cb:1103|driver=ath11k_pci|up=1|carrier=1' in lines and
        lines.endswith('trace_loss=0\ncleanup=0|end='+BOOT+'\n'),'WLAN status')
    total,irq,n,a=map(int,re.findall(r'^enter_exit=(\d+)\|irqs=(\d+)\|ring=(\d+)\|rearm=(\d+)\|bad=0$',lines,re.M)[0])
    exits=[];rings=[];rearms=[];last={};ages=[];seen=collections.Counter()
    for t,c,k in re.findall(r'^(\d+\.\d{6}) ([0-7]) (i0|i1|out|ring|rearm|broadcast|local|rsc|other)$',lines,re.M):
        us=round(float(t)*1e6);seen[k]+=1
        if k in ('out','i0','i1'):last[c]=(k,us)
        if k=='out':exits.append(us)
        if k=='ring':
            rings.append(us)
            if c in last and last[c][0]=='out':
                diff=us-last[c][1];need(diff>=0,'time')
                ages.append(diff)
        if k=='rearm':rearms.append(us)
    need(total==len(exits)+seen['i0']+seen['i1'] and n==len(rings)==a==len(rearms) and
        irq==sum(seen[x] for x in ['broadcast','local','rsc','other']),'trace totals')
    periods=[y-x for x,y in zip(rings,rings[1:])]
    need(all(0<=y-x<500 for x,y in zip(rings,rearms,strict=True)),'rearm latency')
    return dict(idle_exits=len(exits),rings=n,median_interval_us=statistics.median(periods),
                after_exit_within_250us=sum(a<=250 for a in ages),wakeup_cause_proven=False)
def check(d):
    need((d/'record.sh').read_text()==generate() and (d/'service.sh').read_text()==render(),'observation recipes')
    detail=idle(d)
    tests=[count(d,'wl-count'+n+'.log')[1] for n in '23']
    need(tests[0]['source']!=tests[1]['source'],'repeat')
    return dict(boot=BOOT,trace=detail,observations=tests,rounds=sum(v['rounds'] for v in tests),
                empty=sum(v['no_descriptor'] for v in tests),allocation_attempts=sum(v['allocation_attempts'] for v in tests),
                wifi_restarted=False,system_suspended=False,kernel_changed=False,energy_measured=False)
if __name__=='__main__':print(json.dumps(check(Path(sys.argv[1])),indent=2,sort_keys=True))
