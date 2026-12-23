"""Retain all duration samples, including notification delivery after t_max."""
from pathlib import Path
import runpy,re,sys,json
here=Path(__file__).resolve().parent
checks=runpy.run_path(str(here/'verify.py'))
check=checks['check'];sha=checks['sha']
def summarize(obs):
    times=[v['elapsed_ms'] for v in obs]
    used=[v['monotonic_ms'] for v in obs]
    return dict(samples=len(times),min_elapsed_ms=min(times),max_elapsed_ms=max(times),
                after_7000_ms=sum(t>7000 for t in times),min_monotonic_ms=min(used),max_monotonic_ms=max(used),
                overrun_ms=[max(0,t-7000) for t in times],minimum_respected=min(times)>=5000)
def assess(d):
    trial=json.loads((d/'verified.json').read_text())
    check(trial==checks['report'](d),'first revision')
    arith=json.loads((d/'arithmetic.json').read_text())
    check(arith['inputs']==489648 and arith['adjusted']==95950,'interval arithmetic')
    h=sha((d/'timing-rpm/updated.rpm').read_bytes())
    check(h=='b9981e4c9dbb290ed4ca84b2401a934a8187db4f662c4fc2e23f6cd0f21a298d','time candidate')
    check((d/'pack3.log').read_text().count(h+'  updated.rpm')==2,'repeat package')
    check((d/'timing-rpm/payload/etc/dsme/modules.conf').read_bytes()==(d/'rpm/payload/etc/dsme/modules.conf').read_bytes(),'selection')
    hits={}
    for kind,n in [('earlier',4),('slow-earlier',2),('timing-rpm',2),('slow-timing-rpm',2)]:
        for i in range(1,n+1):
            name=kind+str(i);s=(d/(name+'.log')).read_text()
            hits[name]=checks['integrated'](s,kind.startswith('slow-'),kind.endswith('rpm'),True)
    check(any(x['adjustment_reported'] for x in hits.values()),'no second crossing observed')
    check(any(not x['adjustment_reported'] for x in hits.values()),'no same-second control')
    comparison={}
    for tag,values in [('epoll',trial['observations']),('whole_second',hits)]:
        comparison[tag]={}
        for mode in ('normal','delayed'):
            data=[v for v in values.values() if ('pending_active_ms' in v)==(mode=='delayed')]
            comparison[tag][mode]=summarize(data)
            check(comparison[tag][mode]['minimum_respected'],'notification too early')
    return dict(observations=hits,comparison=comparison,vector_check=arith,package=h,
                verified_rollbacks=sum('rollback_headers' in x for x in hits.values()),checked=len(hits),
                hard_deadline_guaranteed=False,phone_power_cost_measured=False,physical_acceptance=False)
if __name__=='__main__':print(json.dumps(assess(Path(sys.argv[1])),sort_keys=True,indent=2))
