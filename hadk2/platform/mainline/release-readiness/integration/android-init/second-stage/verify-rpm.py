#!/usr/bin/env python3
"""Check the actual ephemeral header transaction, including the failed ordering."""
from transaction import recipe, sha, checked, need, LAST, V9, V10, OLD, NEW, material
from pathlib import Path
import re,sys,json
def audit(s,expected):
    lines=s.splitlines()
    def once(item):need(lines.count(item)==1,item)
    need(lines.count('boot='+material.OBSERVED+'|android=1445')==2 and lines.count(LAST+'  -')==2,'live drift')
    records=re.findall(r'^process=(\S+)\|pid=(\d+)\|start=(\d+)$',s,re.M)
    need(len(records)==14 and records[:7]==records[7:] and len(set(records))==7 and records[0]==('lipstick','14607','4401'),'restarts')
    tag,=re.findall(r'^run=(mbl-rpm9[.]\w{8})$',s,re.M)
    once('scope=private|jobs=1|cpu=0|nice=19|net=lo|tmpfs=768|hooks=off')
    once('SHA256SUMS: OK')
    once('single_qt_downgrade=rejected|dependency=als-4')
    once('seed=verified|app_header_included=0|developer=official|support=4|hybris=6')
    once('verified=50|files=83|modules=1393|triggered=0')
    once('verified=50|files=83|modules=1393|hardware_policy=10')
    once('downgrade=10-to-9|verified=50|files=83|real_rpm=untouched')
    once('rollback=verified|restored_headers=753|hybris=6|init_policy=absent|hardware_reboot=0')
    for v in (9,10):
        guard=f'release_guard=0|profile={v}|files=86|links=15'
        once(guard)
        need(guard+'\nmissing_hold=refused|code=12|target_programs_started=0\nprofile_undo=verified|base_unmodified=1|overlay=removed\n' in s,'orphaned guard')
    need(re.search(r'^cleanup=0\|panel=4\|temp=\d+\nsailfish_test=ready\|run='+re.escape(tag)+r'\|scope=rpm-tmpfs\|live_changes=0\nphone_exit=0\n\Z',s,re.M),'exit')
    steps=re.findall(r'^point=(\w+)\|rows=(\d+)\|sha=([a-f0-9]{64})$',s,re.M)
    need([k for k,n,h in steps]=='live live preqt qtreset stripped baseline trial trial next next trial baseline'.split(),'state order')
    for k,n,h in steps:
        b=expected[k+'.tsv']
        need(h==sha(b) and len(b.splitlines())==int(n),k)
    need(expected['trial.tsv'].replace(b'1.hadk2.9\t'+OLD.encode(),b'1.hadk2.10\t'+NEW.encode())==expected['next.tsv'],'unintended upgrade')
    data=re.findall(r'^payload=(before|after)\|entries=(\d+)\|data=([a-f0-9]{64})\|meta=([a-f0-9]{64})$',s,re.M)
    need([k[0] for k in data]==['before','after'] and data[0][1:]==data[1][1:] and data[0][1]=='784','rollback files')
    metrics=re.findall(r'^budget=(\w+)\|temp=(\d+)\|available=(\d+)\|used=(\d+)$',s,re.M)
    need([k for k,*_ in metrics]=='start inputs baseline ready candidate upgraded rollback final'.split(),'resource sampling')
    need(all(int(t)<355 and int(m)>5000000 and int(u)<725000 for _,t,m,u in metrics),'unsafe')
    need(s.count('warning:')==4 and s.count('47394f23: NOKEY')==4 and 'error:' not in s,'diagnostics')
    return dict(run=tag,host_headers=799,transition=[int(n) for k,n,h in steps],
        trial_headers=797,rollback_reference_headers=753,rolled_back_to_live=False,restored_entries=784,restored_data=data[0][2],
        restored_meta=data[0][3],max_dc=max(int(t) for k,t,m,u in metrics),maximum_kib=max(int(u) for k,t,m,u in metrics))
def result(d):
    failed=checked(d/'rpm1/run.log','48827121e65c12034aad7cd4f99a02c3eb540911e6d8a34b287416e45b887550').decode()
    need(failed.endswith('phone_exit=2\n') and 'is needed by (installed) adaptation-marble-sensorfw-als-0.15.3-4' in failed and failed.count(LAST+'  -')==2,'ordering failure')
    cmd,pkgs,data,meta=recipe(d)
    t=d/'rpm2'
    need(checked(t/'invoke.sh','6fc51ca84e5147da17ab112fed0f843980f8c1cbf6c6586f0f937e6c4208795a')==cmd.encode(),'invocation')
    for k,b in meta.items():need((d/'control10'/k).read_bytes()==b,k)
    for k in ('SHA256SUMS','stage.sh','stage-test','control.sha256','remove.names','erase.names','verify.names'):
        need((t/k).read_bytes()==data[k],k)
    need(len(pkgs)==62 and len(data['verify.names'].splitlines())==50 and len(data['next-control.sha256'].splitlines())==83,'receipt size')
    sent=json.loads(checked(t/'transfer.json','c78b33dac31cd7f9e79a1531063346a789c2003cb2bf553f2c1f1f3de034dd2a'))
    need(sent['bytes']==101560320 and sent['limit']==1048576 and sent['bytes']/sent['seconds']<=sent['limit'],'pacing')
    log=checked(t/'run.log','2de99af15137648f23c63c8255079d14ca91b5482f400978b2e99303bc92089e').decode()
    rec=audit(log,data)
    rejected=0
    for token in ['single_qt_downgrade=','boot='+material.OBSERVED,'process=lipstick','SHA256SUMS: OK','absent|hardware_reboot=0',
                  'triggered=0','verified=50','files=83','modules=1393','profile=9','profile=10','missing_hold=refused',
                  'profile_undo=verified','point=baseline','point=live','point=preqt','point=qtreset','point=next','point=trial',
                  'payload=before','entries=784','downgrade=10-to-9','live_changes=0','cleanup=0','phone_exit=0',LAST]:
        need(token in log,token)
        try:audit(log.replace(token,'invalid',1),data)
        except ValueError:rejected+=1;continue
        raise ValueError('accepted '+token)
    return dict(boot=material.OBSERVED,transaction=rec,transfer=sent,negative_cases=rejected,packages_checked=50,
        board_package_count=49,kernel_modules=1393,scriptlets_enabled=False,production_changes=False,
        libhybris=6,previous=V9,updated=V10,key_not_in_test_db='47394f23',
        full_distribution_install=False,physical_rollback_verified=False,release_ready=False)
if __name__=='__main__':print(json.dumps(result(Path(sys.argv[1]).resolve()),ensure_ascii=False,indent=2,sort_keys=True))
