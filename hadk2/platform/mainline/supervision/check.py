"""Read-only verification of the supervision package, timing and lifecycle."""
import ast,json
from stage import *
boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
before='87cd69b756c38152156a1c8c2e55d65eb102439e4995365f0136f17bc860c965'
after='54d65b6a3caea6884d966c989b9713c8ba9f5d3db40b0644467c538a0f2029a3'
def lines(t,*require):
    for k in require:need(k in t,k)
def one(t,r):
    hits=re.findall(r,t,re.M)
    need(len(hits)==1,r)
    return hits[0]
def sample(t):
    need(len(re.findall(r'^t=[0-9.]+\|screen=4$',t,re.M))==2,'screen')
    time=[float(z) for z in re.findall(r'^t=([0-9.]+)\|screen=4$',t,re.M)]
    elapsed=round(time[1]-time[0],2)
    need(22<=elapsed<23,'duration')
    result={}
    for role,pid,units,fds in [('modem',1659,5,9),('camera',8789,2,2),('vibrator',1583,1,1),('ims',12839,0,3),('gnss',12840,0,2)]:
        a,b=[tuple(map(int,row)) for row in re.findall(r'^p='+str(pid)+r'\|start=(\d+)\|self=(\d+)\|child=(\d+)$',t,re.M)]
        need(a[0]==b[0] and b[1]>=a[1] and b[2]>=a[2],'identity')
        n=11 if units else 1
        lines(t,f'probe={role}|supervision=ready|units={units}|pidfds={fds}|period_ms={2000 if units else 0}')
        us,cpu=map(int,one(t,r'^probe='+role+r'\|supervision=end\|rc=0\|checks='+str(n)+r'\|elapsed_us=(\d+)\|cpu_us=(\d+)$'))
        need(22000000<=us<=23000000 and 0<cpu<us,role)
        result[role]={'pid':pid,'start':a[0],'legacy_ticks':sum(b[1:])-sum(a[1:]),'watcher_cpu_us':cpu,'elapsed_us':us,'unit_count':units,'pidfds':fds}
    return elapsed,result
def read(d):
    for p in here.glob('*.py'):ast.parse(p.read_text())
    for p in here.glob('*.sh'):checksh(p.read_text())
    def log(k):
        if k in ('start','forks','after'):
            f,=d.glob(k+'-20261219-*.log')
        else:f=d/(k+'.log')
        t=f.read_text()
        lines(t,'boot='+boot)
        if k not in ('start','after','forks'):
            lines(t,'cleanup=0|screen=4|end='+boot,'phone_probe_exit=0|','rules=1|routes=1','failed=0')
        return t
    lines(log('start'),'fingerprint='+before)
    f=log('forks')
    need(f.count('screen=4')==2,'idle')
    lines(f,'lost=0','cleanup=0|end='+boot)
    fork={int(k):int(v) for k,v in re.findall(r'^parent=(\d+)\|immediate_forks=(\d+)$',f,re.M)}
    nt=[float(t) for t in re.findall(r'^uptime=([0-9.]+)$',f,re.M)]
    need(len(nt)==2 and sum(fork.values())==int(one(f,r'^sample_total=(\d+)$')),'sample total')
    elapsed,by_role=sample(log('shadow2'))
    for r in by_role.values():r['earlier_forks']=fork[r['pid']]
    negative=log('fail2')
    lines(negative,'transient=collected','watch_tests=passed')
    need([(int(a),int(b)) for a,b in re.findall(r'^expected=(\d+)\|rc=(\d+)$',negative,re.M)]==[(n,n) for n in (9,8,8,24,20,21,22,20)],'errors')
    src=d/'build1'
    need((src/'watch.c').read_bytes()==(here/'watch.c').read_bytes() and digest((src/'watcher').read_bytes())==runner,'watcher identity')
    lines((src/'build.log').read_text(),'scope=supervisor|cpu=0|jobs=1|caps=0|bus=absent','private_build_cleaned=yes|rc=0')
    contents=build(d)
    need(len(contents)==19 and (d/'pack1/supervision.spec').read_text()==spec(contents),'layout')
    data,cmd=render(d)
    need(data==(d/'trial2.tar').read_bytes() and cmd==(d/'trial2.sh').read_text(),'trial replay')
    cases=set()
    for k in ('trial1','trial2'):
        result=log(k)
        lines(result,'stage='+after+'|paths=20','restored=798|actual_install=0|tests=0','exit_cases=passed')
        tests=set(re.findall(r'^lifecycle=([a-z]+:[a-z]+)\|units=\d+\|pidfds=\d+\|released=1$',result,re.M))
        need(tests=={r+':term' for r in unitmap}|{'modem:optional','modem:exit','ims:exit','gnss:exit'},'stop handling')
        cases.update(tests)
    for r in unitmap:lines(result,'guard='+r+'|normal=1|reversions=3|restored=3')
    lines(result,'invalid_role=rejected')
    pre=log('check')
    for k in ('check','stage','verify','undo'):
        need((d/(k+'.sh')).read_text()==render_stage(d,k),'replay '+k)
    lines(pre,'preflight=pass|legacy=5|reload=0|activation=0')
    lines(log('stage'),'staged='+after+'|activation=0|legacy=5|rollback_test=1')
    lines(log('verify'),'status=ready|pending=5|reload=0')
    final=log('after')
    lines(final,'fingerprint='+after,'clock_hz=100','routes=1|rules=1','service_watches=0|pending=5|failures=0|temporary=0|panel=4|suspend=0',
        'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    need(final.count('.ko: OK')==6,'audio unchanged')
    for role,r in by_role.items():
        lines(final,f"role={role}|pid={r['pid']}|ticks={r['start']}|service=active|restarts=0|override_loaded=0|actual=legacy|pidfds=0")
    return dict(boot=boot,prefix=prefix,old_headers=798,headers=799,original=before,current=after,package=pin,
        sample_seconds=round(nt[1]-nt[0],2),original_forks=sum(r['earlier_forks'] for r in by_role.values()),separate_route_poller=fork[13640],
        side_by_side_seconds=elapsed,watchers=by_role,old_cpu_us=sum(r['legacy_ticks'] for r in by_role.values())*10000,
        new_cpu_us=sum(r['watcher_cpu_us'] for r in by_role.values()),lifecycle_per_pass=len(cases),isolated_undo=2,
        transient_checks=8,source_mismatches=15,installed=True,active=0,pending=5,route_policy_switched=False,
        production_rollback=False,energy_proven=False,service_restarts=0,boot_changed=False,audio=11,release_accepted=False)
if __name__=='__main__':
    print(json.dumps(read(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
