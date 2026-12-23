#!/usr/bin/env python3
"""Check the private systemd 238 parser, its rollback, and the actual unit graph."""
from unit import *
from validate import one,exact
from collections import Counter
GUARDS=['0eddde5ebe30671f5a2e6af9c3d1f14dbf6b50d3e5ecda05a88d5f8d7f088c35',
        'd96fb67e2e12d7de3a0b5f0f5b8206007efe2b4b1b61a29602ec8f7b94342286']
CURRENT='/usr/libexec/marble-official/start-android'
SELECT='/usr/libexec/marble-policy-launch/select.sh start'
PREP='/usr/libexec/marble-startup/prepare-graphics.sh'
MODULE='zzz-marble-hardware-policy.conf'
def check_view(s,names):
    group=one(s,r'^test_cgroup=private\|scope=(marble-unit-proof\.\w{8})\|root=own$')
    exact(s,'boot='+BOOT+'|lxc=1445|desktop=14607|audio=14539','MainPID=1417','NRestarts=0','ActiveState=active',
       'test_cgroup=removed|populated=0','scope=parser|cgroup=own|generators=0|caps=0|bus=none|network=lo|uid=0',
       'verified_units=4|execution=0|invalid_target_refused=1','cleanup=0|live=unchanged','phone_exit=0',
       '/run/'+group+'/root/run/package/usr/bin/systemd-analyze: OK',
       'warning: analyze.rpm: Header V3 RSA/SHA256 Signature, key ID 47394f23: NOKEY')
    need(s.count('case=')==4 and s.count('status_end=')==4 and s.endswith('phone_exit=0\n'),'runs')
    need('Unknown lvalue' not in s and 'Failed to initialize' not in s,'parser')
    cases=re.findall(r'^case=(\w+)\|status=(\d+)\|lines=\d+\n([\s\S]+?)^status_end=\1$',s,re.M)
    need([(k,v) for k,v,t in cases]==[('original','0'),('candidate','0'),('negative','1'),('reverted','0')],'exit status')
    baseline=None
    for k,v,t in cases:
        loaded=[Path(line).name for line in re.findall(r'^\s*DropIn Path: (.+)$',t,re.M)]
        need(loaded==names+([MODULE] if k in ('candidate','negative') else []),('unit order',loaded))
        commands=re.findall(r'^\s*Command Line: (.+)$',t,re.M)
        start={'candidate':SELECT,'negative':'/test/does-not-exist'}.get(k,CURRENT)
        need(commands==[PREP+' start',start,CURRENT+' stop',PREP+' stop'],('exec',commands))
        need(t.count('not executable:')==int(k=='negative'),'invalid command')
        if k=='negative':exact(t,UNIT+': Command /test/does-not-exist is not executable: No such file or directory')
        missing=sorted(re.findall(r'^(\S+): Failed to load configuration: No such file or directory$',t,re.M))
        need(len(set(missing))==len(missing)==t.count('Failed to load configuration:')==66,'missing entries')
        if baseline is None:baseline=missing
        need(baseline==missing,'new diagnostic')
    return group,baseline
def audit(d):
    names=[Path(k).name for h,k in meta(d)[1:]]
    materialized=json.loads(checked(d/'unit-input.json','c2542132882c4c8739de51cf3699b099c717b056649cbe41fe8abc763a317484'))
    refs={n:h for h,n in (line.split() for line in (d/'joint1/mobile.sha256').read_text().splitlines())}
    for h,p in meta(d)[1:]:
        r=materialized[p]
        need(r['digest']==h and refs[r['source']]==r['package_digest'],'board packages')
    cmd,parts=material(d)
    sessions=set()
    all_missing=[]
    bad=0
    for n,h in enumerate(GUARDS,5):
        folder=d/f'unit{n}'
        need((folder/'envelope.sh').read_text()==cmd,'recipe')
        for k,v in parts.items():need((folder/k).read_bytes()==v,k)
        log=checked(folder/'run.log',h).decode()
        identity,missing=check_view(log,names)
        all_missing.append(missing)
        sessions.add(identity)
        for k in ('status_end=reverted','test_cgroup=removed','caps=0','test_cgroup=private',SELECT,'case=negative',
                  'Command Line: '+CURRENT+'\n','DropIn Path:','/test/does-not-exist is not executable:',
                  'case=candidate|status=0','phone_exit=0','verified_units=4','cleanup=0','Failed to load configuration:'):
            need(k in log,k)
            try:check_view(log.replace(k,'[missing]',1),names)
            except ValueError:bad+=1
            else:raise ValueError('accepted edit: '+k)
    need(len(sessions)==2 and all_missing[0]==all_missing[1],'consistent results')
    counts=Counter(k.rsplit('.',1)[1] for k in missing)
    need(counts==dict(mount=53,service=11,target=2),'missing diagnostics')
    last=checked(d/'unit-end-20261219-131544.log','873768a647f848fcb2ff8426039cbec6b567ab5ad68d02c1713a5688e90b532a').decode()
    exact(last,'boot='+BOOT,'mounts=0','temp_groups=0','active_policy=absent','screen=4|failed=0',
        'boot_final='+BOOT+'|lxc=1445','target=droid-hal-init.service','MainPID=1417','NRestarts=0')
    need('trace=' not in last,'temp path')
    states=re.findall(r'^requirement=(\S+)\nLoadState=(\S+)\nActiveState=(\S+)\nFragmentPath=(.*)$',last,re.M)
    need(sorted(n for n,*x in states)==[x for x in missing if not x.endswith('.mount')],'live source coverage')
    needed=set(one(last,'^Requires=(.+)$').split())|set(one(last,'^Wants=(.+)$').split())
    need(not set(missing)&needed,'direct dependency unresolved')
    need(Counter(x[1] for x in states)==dict(loaded=1,masked=1,**{'not-found':11}),'status output')
    need(('marble-halium-debug-ssh.service','masked','inactive','/dev/null') in states and
         ('nemo-devicelock.service','loaded','active','/usr/lib/systemd/system/jolla-devicelock-encsfa.service') in states,'aliases')
    return dict(boot=BOOT,parser='238+git27-1.17.1.jolla',runs=2,scenarios=8,original=CURRENT,trial=SELECT,
        hooks_unchanged=3,historical_dropins_matched=6,missing=missing,counts=dict(counts),new_missing=0,
        unresolved_direct_dependencies=0,system_status=states,negative_cases=bad,temporary_groups_remaining=0,
        packages_installed=0,units_executed=0,normal_launcher_validation=False,complete_boot=False)
if __name__=='__main__':print(json.dumps(audit(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
