#!/usr/bin/env python3
"""Audit the actual single package update and the later private reversion."""
from verify import *
from release import refreshed,live_source,REVISED
from disk import inputs as disk_inputs,simulate
FINAL='observer-final-20261219-124841.log'
FINAL_SHA='3033332062ef1c877a2698351c4a763eaf7a338a0a8a1e84af0210cbfcd54a2c'
FILEHASH='f775235190da3027e4db61390bb672bfd5c1f8e43d8b53c2f74f1217c33b31af'
STATEHASH='977e2112f457e1eea267e0f56dacdcd8f1898ed313a384d6495875f959fb85d5'
PAYLOAD='8329968d02256766b6edc3da62bfa862cf1e3961a0b4456a72fd4a6882fb855c'
OTHER='e52f672ba568cdfb81b7639e18d96dc5285b930b78d2941677a8924efd855dcf'
OLD=f'{NAME}-0.1-1.aarch64'
NEWER=f'{NAME}-0.1-1.current2.aarch64'
BOARDBEFORE='f7f151ad3efc82830704c6f46fe7abad85a20cc660edf7626ffd20a0e0bb3d7b'
BOARDAFTER='e889132cde1e810afb9bdfcd3c0d60a7c50f6c13861fe2f5a236735775974f12'
def check_update(d):
    cmd,files=disk_inputs(d)
    need('install-unloaded' in cmd and set(files)=={'base.rpm','phone.rpm'},'one-step payload')
    a=verified(d/'disk1/trial.log','fe30991f5553b7ca08799c158d91676be1f63962bac787018822f849a93816bf').decode()
    b=verified(d/'disk2/trial.log','a5789b34655e27c478592df4bf4661d587e41d374e473d0baefadf7f17904499').decode()
    simulate(a)
    for t in (a,b):
        exact(t,'boot='+BOOT+'|kernel=7.2.8','failed=0|bl=4','MainPID=8789','NRestarts=0','ActiveState=active','android=1445',
            'process=dsme-server|pid=328|start=297','socket=27:5340','process=mce|pid=335|start=301',
            'adaptation-marble-native-aw88263s-0.1-11.aarch64','input='+OLD+'|'+PRIOR,'input='+NEWER+'|'+NEWR,
            'source='+OLD+'|sha256='+BASE+'|headers=795|pre=pass|unloaded=1',
            'base.rpm: OK','phone.rpm: OK','phone.rpm.pre: OK','preflight=pass|candidate=one|paths=2|restart=0',
            'check_both_pre_scripts=begin','cleanup=0','phone_exit=0')
        need(t.count('process=')==8 and 'error:' not in t and 'warning:' not in t,'process group')
    exact(b,'action=install-unloaded','staged='+NEWER+'|sha256='+OBSERVER+'|headers=795|only_change=1|reverse_simulation=pass|active=0')
    need(a.partition('\n')[2].split('cleanup=')[0]==b.partition('\n')[2].split('preflight=pass')[0]+'preflight=pass|candidate=one|paths=2|restart=0\n','matched preview')
    first=verified(d/'observer-headers-20261219-124131.log','f05ecb13628906dee8c52b40037685fd064ac25d5025c6a1ec2368b8a009f9cf').decode()
    last=verified(d/'observer-installed-20261219-124254.log','c124ea7f01bbc1d2ceec9be6c30c582fecd54aab815ab68458f7a6074101d69e').decode()
    for t,p,h in [(first,OLD+'|'+PRIOR,BOARDBEFORE),(last,NEWER+'|'+NEWR,BOARDAFTER)]:
        exact(t,'boot='+BOOT,'observer='+p,'other='+OTHER,'board='+h,'end='+BOOT)
        need(int(one(t,r'^headers=795\|temp=(\d+)\|screen=4$'))<350,'power')
    owners=verified(d/'observer-owners3-20261219-123942.log','f8cdb83ff8976ff22d4ca908dbb5225e518cafa993434c9a33560eede86405e6').decode()
    now=verified(d/'observer-after-20261219-124255.log','58290428b6b320a5cb55613c649577791de13f17f39258b62636911ffbb17471').decode()
    for item,capture,key in [(owners,first,BASE),(now,last,OBSERVER)]:
        exact(item,'/etc/dsme/modules.conf|100644|'+CURRENT,'/usr/lib64/dsme/marble-thermal.so|100755|'+key,
            'loaded=0','android=1445','ActiveState=active','failed=0|bl=4','NRestarts=0',one(capture,r'^all=(\w+)$')+'  -')
        need(item.count('trigger=glibc-common|/usr/lib64')==item.count('trigger=')==2 and 'error:' not in item,'triggers')
        need(re.findall(r'^app=(.*)$',item,re.M)==re.findall(r'^process=(.*)$',b,re.M)[2:3]+re.findall(r'^process=(.*)$',b,re.M)[:2]+re.findall(r'^process=(.*)$',b,re.M)[3:],'workers')
    need(verified(d/'observer-triggers-20261219-123952.log','6ff0946a82370d5960cf7348509b5596c359d2798acdbb76cdd896a4fd5853ba').count(b'/sbin/ldconfig\n')==2,'cache')
    for fname,h,ver in [('observer-oldset-20261219-124234.log','d7042b2500f9d044cd9502d8c99393c9640eed4fa5d99ce541e9c9414f42c08a',OLD),
                        ('observer-newset-20261219-124256.log','5bc139d0f9a650caccf159279de6a1c2b977a18aeee9970f295417691c5c59d3',NEWER)]:
        t=verified(d/fname,h).decode()
        exact(t,ver,'boot='+BOOT,'rc1_packages=7|upstream_owners=8|verify=pass|remove_simulation=pass',
              'module=dsme-server|state=pending|pid=328','activation_probe=complete|unmet=6',
              'battery_temperature=i -9999','core_temperature=i -9999','estimate_surface_temperature=i -9999',
              'psi_monitors=0|state=pending','memory=s "unknown"')
    gate=verified(d/'observer-deferred-20261219-124256.log','ba56cb304c05f29901a47d053f9f57b1a58ba8a3b12f7ddcf1d0863fc1b72270').decode()
    exact(gate,'boot='+BOOT+'|kernel=7.2.8|observer='+NEWER+'|'+NEWR,'observer_active=no|reason=new-boot-not-proven')
    return {'before':OLD,'after':NEWER,'unchanged_header_count':794,'other_sha256':OTHER,'verified_reverse_test':True,
            'config_preserved':True,'production_services_unchanged':8,'activation':'pending','pending_checks':6}
def compare_second(t,initial):
    old='24456cd676b7eaab0baa554d38061ee82304d838a6077f0e7c31fab2c492017b'
    def lines(s,refresh):
        label=one(s,r'^run=(marble-board\.\w{8})\|boot='+BOOT+r'\|kernel=7\.2\.8$')
        need(s.count(label)==2,'run identity')
        exact(s,'rollback=verified|headers=795|static_state='+(STATEHASH if refresh else old)+'|old_abi=restored')
        raw=re.findall(r'^budget=(\w+)\|bat=(\d+)\|available_kib=(\d+)\|used_kib=(\d+)$',s,re.M)
        need(len(raw)==15 and s.count('budget=')==15 and all(int(x)<355 and int(a)>5000000 and int(u)<=832*1024 for n,x,a,u in raw),'budgets')
        for prefix in ('before','after'):need(int(one(s,r'^'+prefix+r'_temp=(\d+)$'))<355,'temperature')
        if refresh:
            before='observer_base=current2|real_header=matched'
            after='observer_restored=current2|original_iphb=1'
            exact(s,before,after)
            need(s.index(before)<s.index('baseline=verified')<s.index('dsme_profile=upgrade')<s.index(after)<s.index('rollback=verified'),'order')
            s=s.replace(before+'\n','').replace(after+'\n','')
        # Compare every invariant line, while separately checking the two distinct
        # known rollback tree hashes and the measured device resource samples.
        body=re.sub(r'^budget=(\w+)\|bat=\d+\|available_kib=\d+\|used_kib=\d+$',r'budget=\1',s,flags=re.M)
        body=re.sub(r'^(before|after)_temp=\d+$',r'\1_temp=checked',body,flags=re.M)
        return body.replace(label,'{id}').replace(STATEHASH if refresh else old,'{verified-baseline}'),raw
    a,_=lines(initial,False);b,budget=lines(t,True)
    need(a==b,'changed assembly evidence')
    return dict(max_battery_deci_c=max(int(x[1]) for x in budget),min_available_kib=min(int(x[2]) for x in budget),
                max_used_kib=max(int(x[3]) for x in budget),headers=798,common=797,restored=[795,754],rollback_profile=NEWER)
def evaluate(d):
    change=check_update(d)
    reference=verified(d/'joint1/run.log','9d0c3d5719b59526b5c46998831f5f5a4c8655397b5c3ebab6f78d9117ab027e').decode()
    log=verified(d/'joint2/run.log',FILEHASH).decode()
    for k,v in refreshed(d).items():need((d/'joint2'/k).read_bytes()==v,k)
    rows,inputs=live_source(d)
    need(rows[REVISED]==NEXT_RPM and rows['old-headers']==BOARDAFTER and rows['old/'+NEWER+'.rpm']==CURRENT_RPM,'paired source')
    stream=json.loads((d/'joint2/sent.json').read_text())
    need(stream['limit']==1048576 and stream['bytes']/stream['elapsed']<=stream['limit'] and stream['sha256']==PAYLOAD,'archive')
    assembly=compare_second(log,reference)
    controls=0
    for token in (STATEHASH,'budget=entry','target_abi','sailfish_test=ready','negative=missing-kernel-rejected',
            'observer_base=current2','observer_restored=current2','dsme_profile=upgrade','dsme_profile=clean',
            'etc/dsme/modules.conf: OK','usr/lib64/dsme/marble-thermal.so: OK','original_iphb=1','headers=795','common=797',
            'after_clean_erase=754','phone_exit=0'):
        need(token in log,token)
        try:compare_second(log.replace(token,'changed',1),reference)
        except ValueError:controls+=1
        else:raise ValueError(token)
    last=verified(d/FINAL,FINAL_SHA).decode()
    exact(last,'observer='+NEWER+'|'+NEWR,'all=4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3',
          'running_observer=absent','battery_temperature=i -9999','core_temperature=i -9999',
          'estimate_surface_temperature=i -9999','observer_paths=0','observer_mounts=0','failed=0','health_worker=absent','packages=795',
          OBSERVER+'  /usr/lib64/dsme/marble-thermal.so',CURRENT+'  /etc/dsme/modules.conf',
          'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607',
          'end='+BOOT+'|lxc=1445','delivery=clean|policy=absent|mounts=absent|tmpfs_gone=1',
          'NRestarts=0','ActiveState=active')
    need(last.count('.ko: OK')==6,'module files')
    prior=(d/'observer-afterjoint-20261219-123751.log').read_text()
    for s in ('process=','live=','observed='):
        need([x for x in last.splitlines() if x.startswith(s)]==[x for x in prior.splitlines() if x.startswith(s)],s)
    return dict(boot=BOOT,revision=8,staging=change,stream=stream,joint=assembly,rollbacks_before_after_update=2,
                live_downgraded=False,board_payload=NEXT_RPM,active_kernel='7.2.8',counters=controls,audio=11,
                hadk39=False,hadk48=False,hadk78=False,real_boot=False,physical_rollback=False,release_accepted=False)
if __name__=='__main__':print(json.dumps(evaluate(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
