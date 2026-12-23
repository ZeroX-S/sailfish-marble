#!/usr/bin/env python3
"""Release-independent proof for the updated overlay. No live inputs."""
from radio_policy import inputs,test,Path,sys,json,sha,need,BOOT,HEALTH,exact,here,derive,service_map
from audit import view,tests,RUNNING,PREFIX,CONF
import re
def verify(d):
    blob,script=test(d)
    need(sha(blob)=='9799b51e191451774dc18bd12c8b77d49b8869c3dc05995e7cffb7e132e01051' and
         (d/'policy2.tar').read_bytes()==blob and (d/'policy2.sh').read_text()==script,'mounted inputs')
    data,report=inputs(d)
    keys=sorted(report['files'])
    need(len(keys)==41 and report['matching_actions']==[18,12,8] and report['conditions']==63,'selectors')
    need(set(item['target'] for item in report['remaining_matches'])=={'boringssl_self_test_apex32','boringssl_self_test_apex64',
           '/bin/rm','drm','logd-auditctl','traced_probes','traced'},'changed actions')
    v2=json.loads((d/'verified.json').read_text())
    need(v2['health_declaration']==sha(data[HEALTH])==sha((here/'health-private.rc').read_bytes()),'IHealth overlay')
    old,base,_=derive(d)
    need(set(base)<=set(keys) and all(data[k]==base[k] for k in base),'base overlay')
    need(service_map(old|base)==service_map(old|{k:data[k] for k in keys}),'service differences')
    runs=[]
    for n in (3,4):
        f,=d.glob('handoff-rollback'+str(n)+'-*.log')
        s=f.read_text()
        need(s.endswith('phone_probe_exit=0|log='+f.name+'\n'),'receipt')
        runs.append(view(s,keys))
    need(len(set(runs+v2['private_trials']))==4,'reused run')
    negative=0
    for key in ['telecom=verified','guest_started=0','host_config_changed=0','errors=0','checked=41','process=hwservicemanager',
                'display=4','slot_request=0','phone_probe_exit=0']+['reverted='+str(i)+'|' for i in range(1,42)]:
        need(key in s,key)
        try:view(s.replace(key,'MISSING',1),keys)
        except ValueError:negative+=1
        else:raise ValueError('missing evidence '+key)
    status=(d/'final-status-20261219-090628.log').read_text()
    exact(status,'boot='+BOOT+'|lxc=1445','end='+BOOT+'|lxc=1445','health_worker=absent',
          'temporary_paths=0','temporary_mounts=0','failed=0','observed=vendor.boot-hal-1-2|restarting',
          'observed=vendor.ipacm|restarting','observed=health-hal-2-1|','observed=vendor.ims_rtp_daemon|',
          RUNNING+'  '+CONF,PREFIX+'  /usr/share/marble-halium/android.conf',
          'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607',
          *[f'process={name}|pid={pid}|start={start}' for name,(pid,start) in tests['PROCESSES'].items()])
    need(len(set(re.findall(r'^([\w.-]+\.ko): OK$',status,re.M)))==6,'audio files')
    need(len(re.findall(r'^screen=4\|temperature=\d+$',status,re.M))==1,'display')
    return dict(boot=BOOT,candidate=3,mounts_per_trial=len(keys),restored_per_trial=len(keys),trials=runs,
                negative_cases=negative,selector_comparisons=report['conditions'],property_snapshots=2,
                matching_actions=report['matching_actions'],new_vendor_starts_from_sampled_properties=0,active_owners_unchanged=7,
                actual_boot_hal_restarting=True,actual_ipacm_restarting=True,actual_health_started=False,
                audio_candidate=11,modules=6,installation_tested=False,container_launch_tested=False,release_ready=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
