#!/usr/bin/env python3
"""Full distribution evidence verifier, with no contact with the target."""
from pathlib import Path
import os,sys,re,json,runpy
from full10 import generation,checked,sha,need,set10,QTI,CH,PROFILE,here,material
from set10 import LAST,e,original
BASE=material.OBSERVED
NEVRA='adaptation-marble-init-policy-0.1-1.hadk2.10.aarch64'
LEGACY=runpy.run_path(str(e/'verify.py'))
def exact(s,*values):
    lines=s.splitlines()
    for v in values:need(lines.count(v)==1,v)
def unique(s,p):
    r,=re.findall('^'+p+'$',s,re.M)
    return r
def stable(s):
    rows=re.findall(r'^process=(\S+)\|pid=(\d+)\|start=(\d+)$',s,re.M)
    need(len(rows)==14 and len(set(rows))==7 and rows[:7]==rows[7:],'changed process')
    need(s.splitlines().count('boot='+BASE+'|container=1445')==2 and s.splitlines().count(LAST+'  -')==2,'session')
    return rows[:7]
def application(log,data,delta):
    run=unique(log,r'run=(mbl-estage[.]\w{8})\|mode=combined')
    exact(log,'inputs=795|hashes=verified|scope=private|scratch_mib=2480|jobs=1|cpu=0|nice=19|network=lo',
          'CapEff:\t00000000800400db','CapBnd:\t00000000800400db','NoNewPrivs:\t1','Cpus_allowed_list:\t0',
          'RPM version 4.19.1.1','bootstrap=29|data_nodes=4|system_bus=absent|host_home=absent|rpmdb_absent=1',
          'complete_dependencies=795','radio=1001|nfc=990|wifi=1010|temporary_fp_identity=removed',
          'complete_install=797|base_headers_imported=0|triggers=enabled|target_rpm_count=797',
          'marble_display_defaults=verified|settings=5|scope=vendor-db','installed_release=checked|input_files=99|defaults=2',
          'trial_profile=prepared|wants=14|masks=13|regular=4|quota_extra=removed|external_home=absent',
          'guard=accepted|actual_files=86|actual_links=15|loader_verify=0',
          'marble_halium_mount=ready|system_api=32|vendor_api=32|partitions=read-only|userdata=tmpfs',
          'api32=verified|sources=217|userdata=empty|vndservicemanager=overlaid|android_init=0',
          'original_handoff=refused|root=overlay|home=not-mounted|activation=0',
          'android_cleanup=complete|android_services_started=0|real_home=0',
          'private_profile=removed|lower_digests=unchanged','empty_install=finished|user_data=absent|target_systemd=not_running',
          'package_home=home/appsupport-root|kind=directory|mode=500000:500000:700',
          'journal=0:190:2755|machine_id_bytes=0','filecap=usr/bin/timed|value=','filecap=usr/sbin/mms-engine|value= cap_net_admin=ep')
    need(log.endswith('sailfish_test=ready|run='+run+'|scope=empty-ram-root|mode=combined|host_modifications=0\nphone_exit=0\n'),'result')
    need(unique(log,r'clean=(\d+)\|screen=4\|temp=\d+')=='0' and 'Segmentation fault' not in log,'cleanup')
    need([int(n) for n in re.findall(r'^tool_rpm=(\d+)$',log,re.M)]==list(range(29)),'bootstrap')
    phases=['start','early','manager','core','extras','installed']
    actual=re.findall(r'^state=(\w+)\|count=(\d+)\|hash=([0-9a-f]{64})$',log,re.M)
    need([k for k,n,h in actual]==phases,'states')
    for k,n,h in actual:
        item=data[k+'.tsv']
        need(sha(item)==h and len(item.splitlines())==int(n),'rpmdb '+k)
    need(re.findall(r'^phase=(\w+)\|packages=(\d+)$',log,re.M)==[(k,str(len(data[k+'.lst'].splitlines()))) for k in ['preflight',*phases[1:]]],'transaction')
    hooks=re.findall(r'^scriptlets=(\w+)\|sha=[a-f0-9]{64}\|rows=(\d+)\|deferred=(\d+)\|ignored_systemctl=(\d+)\|bus_missing=(\d+)\|missing_key=(\d+)$',log,re.M)
    need([row[0] for row in hooks]==phases[1:],'scriptlets')
    counts=[sum(int(row[i]) for row in hooks) for i in range(2,6)]
    need(counts==[30,63,31,4] and log.count('offline_bus_errors=core|count=2')==1,'deferred operation counts')
    need('verify=1|rows=40|hash='+sha(delta)+'\n'+delta.decode()+'end_verify=1\n' in log,'changed verify issues')
    tasks=re.findall(r'^first_start_task=(\S+)$',log,re.M)
    need(len(tasks)==9 and 'setcaps-timed.sh' in tasks and 'ssu-update-repos' in tasks,'first boot list')
    checks=re.findall(r'^budget=(\S+)\|available_kib=(\d+)\|temp_dc=(\d+)\|ram_kib=(\d+)$',log,re.M)
    phases='admitted bootstrap early manager core extras installed verified profile'.split()
    if 'run-jobs.sh' in data:phases+=['original','candidate']
    need([k for k,_,_,_ in checks]==phases+['rejected','reference','upgraded'],'budgets')
    need(all(int(m)>4900000 and int(t)<355 and int(u)<2380000 for k,m,t,u in checks),'resource bounds')
    return dict(run=run,peak_dc=max(int(t) for k,m,t,u in checks),min_available_kib=min(int(m) for k,m,t,u in checks),
            peak_tmpfs_kib=max(int(u) for k,m,t,u in checks),nice_denials=int(unique(log,r'nice_reset_denied=(\d+)')),
            installed_total=int(actual[-1][1]),headers_sha=actual[-1][2],offline_events=counts,first_boot_tasks=tasks)
def actual_mounts(log):
    exact(log,'config_prefix='+LEGACY['PREFIX']+'|lines_added=21|sensor=matched|nodes_opened=0',
          'base_config='+LEGACY['CONFIG']+'|codec=1|sysctls=3|binder=3|actual_prefix=matched',
          'policy_config='+LEGACY['CANDIDATE']+'|entries=41|lxc_parser=STOPPED|start=0',
          'stage=reverted|files=41|base_unchanged=1','configuration_revert=verified|live_config_unmodified=1|android_init=not_executed',
          'policy_published=1|inputs=217|mounts=42|owner=0:0:700|base_unchanged=1',
          'outer_config='+PROFILE+'|entries=42|parser=STOPPED|production_launch=0',
          'lxc_exit=0','state_after=STOPPED','groups_clean=1','manifest='+CH,
          'bounds=private|caps=0|nnp=1|devices=0|network=lo|android_init=absent',
          'probe=started|pid=1','probe=finished','nested_before=25','nested_after=25',
          'effective=verified|files=41|boot_service=0|bootctl_request=0|ipa_auto=0|health_interfaces=2|commands_executed=0',
          'lxc_after=STOPPED|originals=217|temporary_groups=0|android_commands=0','policy_unpublished=1|owned=43',
          'selected_rollback=verified|originals=221|private_mounts=0|android_execution=0')
    name=unique(log,r'lxc_before=STOPPED\|name=marble-view-(\w{8})\|scope_entries=42\|isolated=1')
    need(log.splitlines().count('stage=prepared|inputs=217|files=41|config=separate|activation=0')==2,'inner and outer')
    src=re.findall(r'^source=(\d+)\|file=([^|]+)\|device_inode=(\d+:\d+)$',log,re.M)
    seen=re.findall(r'^seen=(\d+)\|file=([^|]+)\|state=ro\|owner=([0-9:]+)\|device_inode=(\d+:\d+)$',log,re.M)
    need([(str(n),p,'0:2000:755' if p=='system/bin/on-post-data.sh' else '0:0:644',inode) for n,p,inode in src]==seen,'source to mount')
    need([int(n) for n,p,i in src]==list(range(1,43)) and len({i for n,p,i in src})==42 and
         len({p for n,p,i in src})==42 and src[-1][1]==QTI,'unique mount count')
    outer=re.findall(r'^parent_ns=(\w+)\|(.+)$',log,re.M)
    guest=re.findall(r'^guest_ns=(\w+)\|(.+)$',log,re.M)
    need(len(outer)==len(guest)==5 and [k for k,v in outer]==[k for k,v in guest]==['mnt','pid','ipc','uts','net']
         and all(a!=b for a,b in zip(outer,guest)),'LXC isolation')
    return name
def check(d,root,cmd,items,receipt,delta):
    log=(root/'run.log').read_text()
    need((root/'invoke.sh').read_text()==cmd,'commands')
    for f in root.iterdir():
        if f.name in items:need(not f.is_symlink() and f.read_bytes()==items[f.name],f)
    def measures(txt):
        need(stable(txt)==stable(receipt),'host drift')
        report=application(txt,items,delta)
        LEGACY['storage_result'](txt)
        name=actual_mounts(txt)
        need(report['run'].endswith('.'+name),'LXC ownership')
        report.update(rollback=LEGACY['roundtrip'](txt,items),mounted_entries=42,init_started=False)
        return report
    report=measures(log)
    altered=0
    for token in ('boot='+BASE,'process=mce','CapBnd:', 'Cpus_allowed_list:', 'phase=core','complete_dependencies=',
        'complete_install=797','state=installed','target_rpm_count=797','triggers=enabled','sha256sum: WARNING:','verify=1|rows=40','test_layer=selected',
        'publication_corrupt','publication=verified','foreign_home=denied','storage_checks=complete','overlay_update=withdrawn',
        'private_profile=removed','policy_published=1','entries=42','tree=rolled-back','tree=retained','policy_config=','outer_config=','root_roundtrip=verified',
        'sailfish_test=ready','phone_exit=0','profile=prepared','marble_display_defaults=verified','stage=reverted','live_config_unmodified=1',
        'lxc_exit=0','actual_files=86','groups_clean=1','guest_ns=pid','seen=42','manifest='+CH,'policy_unpublished=1','originals=221'):
        need(token in log,token)
        try:measures(log.replace(token,'spoiled',1))
        except (ValueError,IndexError,KeyError):altered+=1;continue
        raise ValueError('accepted '+token)
    return {**report,'rejected_records':altered,'sha256':sha(log.encode()),'folder':root.name}
def verify(d,roots,first=False):
    if first=='--switch':
        import upgrade10
        cmd,items=upgrade10.generation(d)
    elif first:
        import first10
        cmd,items=first10.generation(d)
    else:cmd,items=generation(d)
    pin=d/'input1'
    text=(pin/'run.log').read_text()
    meta=json.loads((pin/'transfer.json').read_text())
    need(meta['sha256']=='c947a02367a06c59ca410ca903c073a7fe6ee6d9ceb70dd544352d93c40aaf9e' and meta['total']==553277440,'measured input')
    need(meta['rpm_sha256_checks']==795 and meta['total']/meta['elapsed']<meta['limit']==1048576,'pacing')
    need('files=795|input_sha='+sha((pin/'inputs.sha256').read_bytes())+'|' in text,'cache')
    delta=checked(d.parent/'standalone-20261219/results/standalone/root3-report/all.verify','dac511751f1c4b982652dd4c1bc1de3aa815dea2ebff308767175cef04b7b74d')
    tests=[check(d,d/k,cmd,items,text,delta) for k in roots]
    if first:
        from verify_jobs import jobs
        for k,report in zip(roots,tests,strict=True):report['first_start']=jobs((d/k/'run.log').read_text(),items)
    if first=='--switch':
        from verify_switch import transitions
        for k,report in zip(roots,tests,strict=True):report['direct_policy']=transitions((d/k/'run.log').read_text(),items)
    need(len(set(x['run'] for x in tests))==len(roots)>0,'unique runs')
    return dict(boot=BASE,scope='isolated non-booted tmpfs',cache=set10.cache(d),transfer=meta,profile=10,tests=tests,
          package_count=795,scriptlets=True,triggers=True,rpm_verify_exit=1,unresolved_rpm_lines=40,changed_vs_previous_verify=0,
          previous_kernel_active=True,original_system_modified=False,physical_restore=False,release_ready=False)
if __name__=='__main__':
    first=sys.argv[2] if len(sys.argv)>2 and sys.argv[2] in ('--first','--switch') else False
    roots=sys.argv[3:] if first else sys.argv[2:]
    need(roots and all(re.fullmatch(r'case[0-9]+',n) for n in roots),'full install sessions')
    print(json.dumps(verify(Path(sys.argv[1]).resolve(),roots,first),indent=2,sort_keys=True))
