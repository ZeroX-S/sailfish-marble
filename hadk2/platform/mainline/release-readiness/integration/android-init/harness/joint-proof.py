#!/usr/bin/env python3
"""Compare revision nine with the complete live-root-backed revision eight inventory."""
from joint9 import inputs,recipe,RPM,NEVRA,HEADER,OLD_HEADER
from validate import *
PRIOR='f775235190da3027e4db61390bb672bfd5c1f8e43d8b53c2f74f1217c33b31af'
LOG='e52eddb02efb03ade60d33f5b9dd7541a9bbf4cc1d0ac197664be63616f936a4'
FINAL='launch-end-20261219-131041.log'
FINALPIN='341e8f8be776e56237fd258d6c32d146064fece29aa8dc918f8f68665e6fe20a'
LATE='progress-after-20261219-131043.log'
LATEPIN='ff6388c0e13e468ebddae4bcd6e2a0b083c102239b3999f03e213162ffae3912'
def match_recipe(d):
    rows,parts=inputs(d)
    out=d/'joint1'
    for k,b in recipe(d).items():need(b==(out/k).read_bytes(),k)
    sent=json.loads((out/'sent.json').read_text())
    need(sent['bytes']==150097920 and sent['limit']==1048576 and sent['elapsed']<218
        and sent['bytes']/sent['elapsed']<=sent['limit'] and sent['sha256']=='bdfe87bf6a21fa24dac2676fe3b39074a122c49b36f0ea346bae07ed5f26b520','inputs')
    need(parts['board/'+NEVRA+'.rpm']==(d/'pack2/policy.rpm').read_bytes(),'deployment')
    need(rows['old-headers']=='e889132cde1e810afb9bdfcd3c0d60a7c50f6c13861fe2f5a236735775974f12','baseline')
    return sent
def invariant(s,new):
    name=one(s,r'^run=(marble-board[.]\w{8})\|boot='+BOOT+r'\|kernel=7\.2\.8$')
    need(s.count(name)==2 and s.endswith('transfer_cleaned=yes|rc=0\nphone_exit=0\n'),'termination')
    exact(s,'mobile_pair=verified|headers=798|common=797|substitution=droid-config-halium-marble|candidate_only=49|hybris=6',
        'limits=cpu0|nice=19|ram_mib=832|jobs=1','target_abi=7.2.8-marble-hadk2','SHA256SUMS: OK',
        'input=verified|packages=96|device_headers=795|board_headers=40|static_deltas=10|absent_links=8',
        'rollback=verified|headers=795|static_state=977e2112f457e1eea267e0f56dacdcd8f1898ed313a384d6495875f959fb85d5|old_abi=restored',
        'observer_base=current2|real_header=matched','observer_restored=current2|original_iphb=1','after_clean_erase=754',
        'sailfish_test=ready|run='+name+'|scope=tmpfs-board-rpm|production_modified=0|boot_changed=0')
    need(s.count('warning:')==8 and '\nerror:' not in s,'warnings')
    for role in ('upgrade','clean'):
        mark=f'installed_policy={role}|header='+(HEADER if new else OLD_HEADER)+'|hooks=absent'
        exact(s,mark,'delivery=verified|root='+role+'|attempts=3|reverts=3|negative=16|scratch=removed|original=unchanged',
              'dsme_profile='+role+'|observer=1.hadk2.8|time_source=marble-iphb|services_started=0',
              'board='+role+'|rpm_verify=43|kernel_modules=1393|loose=103|legacy_links=0|appledouble=0|scripts=disabled|dependencies=checked')
        if new:
            a='launcher_verified='+role+'|branch=original|explicit=ok|duplicate=rejected|production_changes=0'
            b='launcher_removed='+role+'|paths=0'
            exact(s,a,b)
            need(a+'\n'+mark in s and b+'\nremoved=policy|root='+role in s,'stage order')
            s=s.replace(a+'\n','').replace(b+'\n','').replace(mark,mark.replace(HEADER,OLD_HEADER))
    windows=re.findall(r'^budget=(\w+)\|bat=(\d+)\|available_kib=(\d+)\|used_kib=(\d+)$',s,re.M)
    need(len(windows)==15==s.count('budget=') and all(int(t)<355 and int(a)>5000000 and int(u)<=832*1024 for phase,t,a,u in windows),'resource guards')
    need(all(int(one(s,r'^'+phase+r'_temp=(\d+)$'))<355 for phase in ('before','after')),'start and end temperature')
    changes=re.sub(r'^budget=(\w+)\|bat=\d+\|available_kib=\d+\|used_kib=\d+$',r'budget=\1',s,flags=re.M)
    changes=re.sub(r'^(before|after)_temp=\d+$',r'\1_temp=sampled',changes,flags=re.M)
    return changes.replace(name,'{checked-run-id}'),dict(peak_temp_dC=max(int(x[1]) for x in windows),
                 max_tmpfs_KiB=max(int(x[3]) for x in windows),low_available_KiB=min(int(x[2]) for x in windows),run=name)
def audit(d):
    trial=checked(d/'joint1/run.log',LOG).decode()
    baseline=checked(d.parent/'power-session-20261219/joint2/run.log',PRIOR).decode()
    before,prior=invariant(baseline,False)
    body,stats=invariant(trial,True)
    need(body==before and stats['run']!=prior['run'],'candidate invariant')
    controls=0
    for marker in ('installed_policy=clean','launcher_verified=clean','launcher_removed=upgrade','launcher_removed=clean',
         'launcher_verified=upgrade','negative=missing-kernel-rejected','services_started=0','dsme_profile=upgrade','SHA256SUMS: OK',
         'target_abi=','budget=clone','headers=795','common=797','kernel_modules=1393','scriptlets=not_executed',
         'observer_restored=current2','legacy_links=0','transfer_cleaned=yes','phone_exit=0',HEADER):
        need(marker in trial,marker)
        try:b,_=invariant(trial.replace(marker,'[omitted]',1),True)
        except ValueError:controls+=1
        else:
            need(b!=before,'incomplete '+marker)
            controls+=1
    last=checked(d/FINAL,FINALPIN).decode()
    exact(last,'observer_paths=0','observer_mounts=0','launcher_absent=1|private_cgroups=0','outside_mounts=0',
        'android=1445|state=RUNNING','screen=4|failed=0','stage=/run/marble-halium|mode=0:0:755','running_observer=absent',
        'delivery=clean|policy=absent|mounts=absent|tmpfs_gone=1','packages=795','MainPID=1417','NRestarts=0',
        'all=4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3','failed=0','health_worker=absent',
        'observed=vendor.boot-hal-1-2|restarting','observed=vendor.ipacm|restarting','observed=health-hal-2-1|',
        'end='+BOOT+'|lxc=1445','audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    need(last.count('.ko: OK')==6 and 'retained=' not in last,'audio and clean state')
    for name,(p,tick) in health['PROCESSES'].items():exact(last,f'process={name}|pid={p}|start={tick}')
    current=progress['evaluate'](checked(d/LATE,LATEPIN).decode(),BOOT,'1417')
    initial=json.loads(checked(d/'verified.json','2774d8e1dbde163df1b2423827a285f8a53036ee1a6f0e877ea3caeb189950e9'))['production']
    need(current['pending']==initial['pending'] and current['post_data_chains']==initial['post_data_chains'] and
        current['markers_present']==4 and current['health_wait']>0 and not current['ready'],'production outcome')
    return dict(boot=BOOT,revision=9,package=NEVRA,rpm=RPM,header=HEADER,stream=match_recipe(d),
            post=current,controls=controls,stats=stats,profile='original',device_packages=795,audio=11,
            packages=49,roots=2,restored=[795,754],headers=798,common=797,legacy_link_warnings=8,
            policy_reverts=6,policy_refusals_per_root=16,production_changes=False,
            full_assembly_scripts=False,real_boot=False,physical_rollback=False,release_accepted=False)
if __name__=='__main__':print(json.dumps(audit(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
