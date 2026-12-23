"""Verify real timer traces separately from same-device userspace C model results."""
from model import generate,verify
from trace import check,BOOT,count
from inputs import need,sha
from pathlib import Path
import re,json,sys
def result(d):
    def log(k):return (d/(k+'.log')).read_text()
    c=check(d)
    need(c==json.loads((d/'rings.json').read_text()),'trace witness')
    old,new,info=verify(d)
    need(info['exact_reverse'] and not info['installed'],'patch')
    need('CONFIG_HZ=250\n' in log('measure-options') and 'CONFIG_ATH11K_PCI=m\n' in log('measure-options'),'timer clock and driver')
    need('unsupported=funcgraph-retval' in log('wlan-count1'),'capture limitation')
    need('lux=0|raw=93.4287' in log('ambient1') and 'events=1|public=1|malformed=0|closed=1' in log('ambient1'),'light')
    data=log('timers1')
    need(BOOT in data and 'trace_loss=0\ncleanup=0' in data and data.count('display=4|suspend=0')==2,'status snapshots')
    funcs=dict((a,int(b)) for a,b in re.findall(r'^function=(\w+)\|count=(\d+)$',data,re.M))
    total,n=map(int,re.findall(r'^events=(\d+)\|resolved=(\d+)$',data,re.M)[0])
    need(sum(funcs.values())==n==total and funcs['ath11k_dp_service_mon_ring']==863,'timer coverage')
    def costs(text,key):
        f=re.findall(r'^'+re.escape(key)+r'(\d+)$',text,re.M)
        need(len(f)==2,key);return int(f[1])-int(f[0])
    data=log('sample1')
    span=[float(x) for x in re.findall(r'^sample=\w+[|]time=([\d.]+)[|]screen=4[|]suspend=0',data,re.M)]
    need(len(span)==2 and data.endswith('stable=1|display=4|gpu=suspended|end='+BOOT+'\n'),'base')
    overhead={k:costs(data,'us=marble-'+k+'.service|') for k in ['halium-modem','ims-ipv6-policy','halium-camera','halium-vibrator','official-ims','official-gnss']}
    android=log('containers1')
    bounds=[float(x) for x in re.findall(r'^sample=\w+\|time=([\d.]+)\|boot='+BOOT+r'\|display=4$',android,re.M)]
    need(len(bounds)==2 and 16<=bounds[1]-bounds[0]<18 and android.endswith('end='+BOOT+'\n'),'container sample')
    container=costs(android,'us=/sys/fs/cgroup/lxc.payload.android/cpu.stat|')
    compiled=log('run1/build')
    need('scope=wlan-timer-model|jobs=1|cpu=0|units=1|vmem_kib=155648|caps=0|device_nodes=4' in compiled and
        'private_build_cleaned=yes|rc=0' in compiled and compiled.endswith('exit=0\n') and
        compiled.count('selection=512|allowed=1|reset=8|wrap=1|resume=1|hz=250')==2,'isolated checks')
    binary=sha((d/'run1/lifecycle').read_bytes())
    need(binary=='5028961b96eaf25706710c83e6e5b45988f5142cb0ef216fc9daefc31daeec86' and binary+'  lifecycle\n' in compiled,'model')
    for k,v in generate(d).items():
        need((d/'run1'/k).read_bytes()==v and sha(v)+'  source/'+k+'\n' in (d/'run1/inputs.sha256').read_text(),'source '+k)
    slow=0
    for idx in ('2','3'):
        obs,stats=count(d,'wl-count'+idx+'.log')
        streak=long=0
        for rows in obs:
            streak=streak+1 if not any(rows) else 0
            if streak>=4:long+=1
        n=len(obs);slow+=long
        expected=f"rounds={n}|visits={2*n}|refills={stats['allocation_attempts']}|request10={n-long}|request20={long}"
        need(compiled.splitlines().count(expected)==2,'cadence')
    return dict(observed=c,boot=BOOT,service_sample_seconds=round(span[1]-span[0],2),service_cpu_us=overhead,
       container_sample_seconds=round(bounds[1]-bounds[0],2),container_cpu_us=container,all_timer_events=total,mon_ring_callbacks=funcs['ath11k_dp_service_mon_ring'],
       candidate_sha256=info['patch'],model_sha256=binary,model_cases=512,passes=2,replayed_rounds=c['rounds'],
       replay_request_20_ms=slow,replay_request_10_ms=c['rounds']-slow,kernel_built=False,installed=False,
       wifi_link_tested_with_patch=False,release_accepted=False)
if __name__=='__main__':print(json.dumps(result(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
