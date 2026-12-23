"""Review complete, signed-index-pinned RPM inputs and abutting phone runs.
All work is local. Headers are inspected without re-hashing the full archive.
"""
from assemble import *
from rpm_survey import source_review
from storage import derived
from cleanup import clear

BOOT=LIVE
DBSTATE='4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3  -'
RECEIPTS={
  1:'9df4fa859b8e9015af58d317675d52dc72a535a6bc9cd48011a6663145dd6f21',
  2:'dfe06e6c911e7a3856a3ead72f505d38436a6955c1e45eea9558de095a345008',
  3:'ee09969fc24dd9c8fdd3e1f7c74a30b191d214e8f4afbe383d828c878dadc2ba',
  4:'097fcd87faee3cc3c1cc30e90fd1a16a7a3b26434fe596498c2481d1fb195a59',
  5:'d6bcf029b831708984fde3adc07a4be55d4acb09946ebeac3bdf45f2d6fadbe1',
  6:'8be2ce26edddb7e50944cca557f3aa6c61b109db54e76b81d4817d8862120eb9'}
PREFIX='90b93493f03c9456ae2cf889304f5466fd599e1ef849d90d65dfa1545f258e25'
CONFIG='314e6bcf61478884d1c44b986c2a34cb44cb618abb506b1e5cc0b5f241671982'
CANDIDATE='b785532a802de89a701ed7705b69c188c4d7ca194dbae9cc97ff68fc547f7f9e'
def one(data,pat):
    value,=re.findall('^'+pat+'$',data,re.M)
    return value
def exact(s,*values):
    lines=s.splitlines()
    for value in values:need(lines.count(value)==1,value)
def state(s):
    records=re.findall(r'^process=\S+\|pid=\d+\|start=\d+$',s,re.M)
    need(len(records)==14 and len(set(records))==7 and records[:7]==records[7:],'host restart')
    need(s.splitlines().count('boot='+BOOT+'|container=1445')==2 and s.splitlines().count(DBSTATE)==2,'system changed')
    return records[:7]
def completed(s,expected,delta):
    tag=one(s,r'run=(mbl-image9[.]\w{8})\|mode=combined')
    exact(s,'inputs=795|hashes=verified|scope=private|scratch_mib=2480|jobs=1|cpu=0|nice=19|network=lo',
             'CapEff:\t00000000800400db','CapBnd:\t00000000800400db','NoNewPrivs:\t1','Cpus_allowed_list:\t0',
             'RPM version 4.19.1.1','bootstrap=29|data_nodes=4|system_bus=absent|host_home=absent|rpmdb_absent=1',
             'complete_dependencies=795','radio=1001|nfc=990|wifi=1010|temporary_fp_identity=removed',
             'complete_install=797|base_headers_imported=0|triggers=enabled|target_rpm_count=797',
             'marble_display_defaults=verified|settings=5|scope=vendor-db',
             'installed_release=checked|input_files=99|defaults=2',
             'trial_profile=prepared|wants=14|masks=13|regular=4|quota_extra=removed|external_home=absent',
             'guard=accepted|actual_files=86|actual_links=15|loader_verify=0',
             'marble_halium_mount=ready|system_api=32|vendor_api=32|partitions=read-only|userdata=tmpfs',
             'api32=verified|sources=217|userdata=empty|vndservicemanager=overlaid|android_init=0',
             'original_handoff=refused|root=overlay|home=not-mounted|activation=0',
             'android_cleanup=complete|android_services_started=0|real_home=0',
             'private_profile=removed|lower_digests=unchanged','empty_install=finished|user_data=absent|target_systemd=not_running',
             'package_home=home/appsupport-root|kind=directory|mode=500000:500000:700',
             'journal=0:190:2755|machine_id_bytes=0','filecap=usr/bin/timed|value=','filecap=usr/sbin/mms-engine|value= cap_net_admin=ep')
    need(s.endswith('sailfish_test=ready|run='+tag+'|scope=empty-ram-root|mode=combined|host_modifications=0\nphone_exit=0\n'),'terminal state')
    need(one(s,r'clean=(\d+)\|screen=4\|temp=\d+')=='0','cleanup')
    need([int(n) for n in re.findall(r'^tool_rpm=(\d+)$',s,re.M)]==list(range(29)),'bootstrap')
    states=re.findall(r'^state=(\w+)\|count=(\d+)\|hash=([0-9a-f]{64})$',s,re.M)
    need([key for key,n,h in states]==['start','early','manager','core','extras','installed'],'installation order')
    for k,n,h in states:
        b=expected[k+'.tsv']
        need(sha(b)==h and len(b.splitlines())==int(n),'actual root rpmdb '+k)
    need(re.findall(r'^phase=(\w+)\|packages=(\d+)$',s,re.M)==[(k,str(len(expected[k+'.lst'].splitlines()))) for k in ['preflight','early','manager','core','extras','installed']],'package groups')
    hooks=re.findall(r'^scriptlets=(\w+)\|sha=[a-f0-9]{64}\|rows=(\d+)\|deferred=(\d+)\|ignored_systemctl=(\d+)\|bus_missing=(\d+)\|missing_key=(\d+)$',s,re.M)
    need([k[0] for k in hooks]==['early','manager','core','extras','installed'],'hooks')
    notices=[sum(int(r[i]) for r in hooks) for i in range(2,6)]
    need(notices==[30,63,31,4] and s.count('offline_bus_errors=core|count=2')==1,'warnings')
    need(int(one(s,r'nice_reset_denied=(\d+)'))>0,'nice')
    need('verify=1|rows=40|hash='+sha(delta)+'\n'+delta.decode()+'end_verify=1\n' in s,'unexplained deltas')
    tasks=re.findall(r'^first_start_task=(\S+)$',s,re.M)
    need(len(tasks)==9 and 'setcaps-timed.sh' in tasks and 'ssu-update-repos' in tasks,'first startup jobs')
    temps=re.findall(r'^budget=(\S+)\|available_kib=(\d+)\|temp_dc=(\d+)\|ram_kib=(\d+)$',s,re.M)
    need([k for k,*_ in temps[:9]]==['admitted','bootstrap','early','manager','core','extras','installed','verified','profile'],'sample order')
    need(all(int(m)>4900000 and int(t)<355 and int(r)<2380000 for k,m,t,r in temps),'limits')
    return dict(run=tag,peak_dc=max(int(t) for k,m,t,r in temps),min_available_kib=min(int(m) for k,m,t,r in temps),
                peak_tmpfs_kib=max(int(r) for k,m,t,r in temps),nice_denials=int(one(s,r'nice_reset_denied=(\d+)')),
                first_start_files=tasks)
def storage_result(s):
    exact(s,'test_layer=selected|old_guard=passed','publication_corrupt=67','publication=verified|duplicate=63',
          'foreign_home=denied|other_tmpfs=34|same_fs_bind=35','storage_checks=complete|graphics_started=0|system_authorized=0',
          'overlay_update=withdrawn|retained_root_digests=86')
    expect=[('root',0),('home',0),('old-kernel',41),('entrypoint',41),('wrong-volume',32),('traversal',32),('no-input',31),
            ('missing-marker',38),('indirect-marker',38),('stale-marker',40),('unprotected',37),('confirmation-enabled',38),
            ('altered-fstab',40),('restored',0)]
    need(re.findall(r'^layout=([^|]+)\|rc=(\d+)$',s,re.M)==[(key,str(n)) for key,n in expect],'mount checks')
    need(s.count('sha256sum: WARNING: 1 of 5 computed checksums did NOT match')==2,'two intentional errors')
def configuration(s):
    exact(s,'config_prefix='+PREFIX+'|lines_added=21|sensor=matched|nodes_opened=0',
             'base_config='+CONFIG+'|codec=1|sysctls=3|binder=3|actual_prefix=matched',
             'stage=prepared|inputs=217|files=41|config=separate|activation=0',
             'policy_config='+CANDIDATE+'|entries=41|lxc_parser=STOPPED|start=0',
             'stage=reverted|files=41|base_unchanged=1',
             'configuration_revert=verified|live_config_unmodified=1|android_init=not_executed')
def roundtrip(s,expected):
    exact(s,'root_roundtrip=verified|old=796|new=797|layers_discarded=2|production_transaction=0')
    rc=one(s,r'direct_downgrade=(\d+)')
    need(int(rc)!=0 and s.count('modules.conf: FAILED')==1,'legacy preinstall')
    rows=re.findall(r'^tree=([a-z-]+)\|headers=(\d+)\|sha=(\w+)\|files=(\d+)\|rpm_verify=0$',s,re.M)
    need([r[0] for r in rows]==['initial','rejected','reference','upgraded','rolled-back','retained'],'root cycle')
    for k,n,h,files in rows:
        key='previous' if k in ('reference','rolled-back') else 'installed'
        data=expected[key+'.tsv']
        need(int(n)==len(data.splitlines()) and h==sha(data),'headers '+k)
        need(int(files)==len(expected[key+'.digests'].splitlines()),'payload '+k)
    return dict(direct_downgrade_exit=int(rc),old_verified_paths=9,updated_verified_paths=70,rollback_by_discard=True,
                restored_previous_headers=796,returned_target_headers=797,physical=False)
def clean_state(d):
    review=source_review(d)
    need(json.loads(checked(d/'survey.json','3d6870481f1a3772b2b046c13b6dbb1e1bd90fb2a433c19670b8b0c5a496083b'))==review,'header survey')
    _,_,cmd=recipe(d)
    stage=d/'input1'
    need((stage/'invoke.sh').read_text()==cmd,'input code')
    receipt=checked(stage/'run.log','456fbcf3b2aaf06db77083950583b623cc2d89b7653757c599352f328e33a2c7').decode()
    need(receipt.endswith('result=0|cache=1\nphone_exit=0\n') and 'files=795|input_sha='+sha((stage/'inputs.sha256').read_bytes())+'|' in receipt,'input log')
    speed=json.loads((stage/'transfer.json').read_text())
    need(speed['sha256']=='3355a3ef10329d4995c70e04f8933a1bdabde25ccc0951faf4e1a4c863b646fa' and
         speed['total']==553277440 and speed['rpm_sha256_checks']==795 and speed['total']/speed['elapsed']<speed['limit']==1048576,'input stream')
    processes=state(receipt)
    requirements=checked(d/'empty-req-20261219-161736.log','6a67baa0deff828ef21b54689eb27ff409989a48e9c9209d2ee71868b5910273').decode()
    cfg=checked(d/'empty-config-20261219-164331.log','238325647f757637422a64a394dee176aa51e3e5ebd766f128a58d206fdb2bb9').decode()
    need(all(s.startswith('boot='+BOOT) and 'end='+BOOT in s for s in (requirements,cfg)),'preflight witness')
    need('screen=4' in requirements and all(p in requirements for p in processes),'admission')
    need('node=binder|id=1f9:1' in cfg and 'node=fastrpc-sdsp|id=a:105' in cfg and cfg.count(': OK')==3,'binding')
    base=checked(d.parent/'standalone-20261219/results/standalone/root3-report/all.verify','dac511751f1c4b982652dd4c1bc1de3aa815dea2ebff308767175cef04b7b74d')
    t=directory(d)
    old=json.loads((t/'db.json').read_text())
    install,items=generated(d,'combined')
    partial=items['installed.tsv'].replace(b'b1982a5d78006750e9d0a3e57b745ed0755c600e', b'46c9a6073ca2d969cbd976beb83e987f7169fc78')
    need(sha(partial)==old['installed_sha']!=sha(items['installed.tsv']),'reimported key record')
    return review,processes,base,install,items
RECEIPTS.update({7:'7ae2e7a06671e699fc37c9f7df61547092b5af328110cee0feb2a4652dc9266c',
    8:'03636a16bb05321c4bb563d3c5ec8cc0a70a0c2433fbde96a6c5eb4dfbeb4663',9:'28d2f09d41fa12865227dc19410dfeee8664b1874d70505740530337c2679934'})
def verify(d):
    review,procs,delta,install,items=clean_state(d)
    sessions={k:checked(d/f'case{k}/run.log',h).decode() for k,h in RECEIPTS.items()}
    for i,s in sessions.items():
        need(state(s)==procs,'host continuity')
        if i in (1,2,3,7):
            need('sailfish_test=ready' not in s and s.endswith('phone_exit='+str({1:37,2:63,3:37,7:1}[i])+'\n'),'discarded run')
    need('direct_downgrade=1' in sessions[7] and 'tree=reference|headers=796' in sessions[7],'intermediate state')
    need('unexpected_home_data=1' in sessions[2] and 'guard=accepted|' in sessions[3],'interrupted attempts')
    names=set()
    selected=[]
    for k in (4,5,6,8,9):
        s=sessions[k]
        observation=completed(s,items,delta)
        names.add(observation['run'])
        if k>=5:storage_result(s)
        if k>=6:configuration(s)
        if k>=8:
            steps=roundtrip(s,items)
            exact(s,'layer=newer|depth=1|matches=1','layer=earlier|depth=2|matches=2','discarded=earlier','discarded=newer')
            folder=d/f'case{k}'
            need((folder/'invoke.sh').read_text()==install and (folder/'SHA256SUMS').read_bytes()==items['SHA256SUMS'],'command source')
            for key in ['isolate.sh','radio.sh','accounts.sh','configure.sh','android.sh','combined.sh','test-storage.sh',
                        'publish-test.sh','layers.sh','roundtrip.sh','installed.tsv','previous.tsv','installed.digests','previous.digests']:
                need((folder/key).read_bytes()==items[key],key)
            ctl=json.loads((folder/'control.json').read_text())
            need(ctl['bytes']==2846720 and ctl['mode']=='combined' and ctl['bytes']/ctl['elapsed']<ctl['limit']==RATE,'control budget')
            selected.append(observation)
    need(len(names)==5 and len(selected)==2 and selected[0]['first_start_files']==selected[1]['first_start_files'],'independent roots')
    material,profile=derived(d)
    need(all((d/'storage'/k).read_bytes()==v for k,v in material.items()),'init and checks')
    need(len(profile['after'])==14 and profile['changed_paths']==13,'volatile payload')
    need(json.loads((d/'storage.json').read_text())==profile,'integrated init')
    need(profile['updated']==sha(items['storage-init']) and items['storage-init'].count(items['publish'])==1,'published source')
    need(json.loads((d/'mounts.json').read_text())==dict(input_shapes=2,refused=40,physical_boot=False,source='synthetic'),'mount negatives')
    end=checked(d/'empty-finish-20261219-165737.log','fe80da647736b7e1198e258985cbb5a73a7bcf63b21dc9e90199fe13c74c9846').decode()
    need((d/'finish.sh').read_text()==clear(d),'cleanup script')
    need('cache_released=1|input='+archive_id(d)+'|rpm_files=795' in end and end.endswith('production_root=unchanged|temporary_mounts=0|candidate_installed=0\n'),'cleanup state')
    need(end.count('.ko: OK')==6 and 'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607' in end and
         'boot_end='+BOOT in end and 'screen=4' in end and 'observed_os_packages='+DBSTATE.split()[0] in end and
         all(p in end for p in procs),'final phone state')
    # Active negative controls for both final runs. Never write changed logs.
    rejected=0
    for k in (8,9):
        for tag in ['boot='+BOOT,'process=mce','CapBnd:', 'Cpus_allowed_list:', 'phase=core','complete_dependencies=',
                 'state=start','state=installed','triggers=enabled','verify=1|rows=40','loader_verify=0',
                 'package_home=home/appsupport-root','inputs=217','userdata=empty','publication_corrupt=67',
                 'entrypoint|rc=41','same_fs_bind=35','old-kernel|rc=41','direct_downgrade=1','tree=upgraded',
                 'tree=rolled-back','tree=retained','policy_config='+CANDIDATE,'root_roundtrip=verified','sailfish_test=ready',
                 'phone_exit=0','profile=prepared','marble_display_defaults=verified','stage=reverted','live_config_unmodified=1']:
            s=sessions[k];need(tag in s,tag)
            altered=s.replace(tag,'X',1)
            try:
                need(state(altered)==procs,'changed')
                completed(altered,items,delta);storage_result(altered);configuration(altered);roundtrip(altered,items)
            except ValueError:rejected+=1
            else:raise ValueError('corrupt trace accepted '+tag)
    return dict(boot=BOOT,device_kernel='7.2.8',target_kernel='7.2.8-marble-hadk2',input_packages=review['packages'],
        input_bytes=review['input_total'],host_rpmdb_import=False,scriptlets=True,triggers=True,dependency_check=True,
        full_runs=selected,earlier_partial_runs=[1,2,3,7],start_headers=0,installed_headers=797,imported_keys=2,
        previous_key_header_difference=1,actual_rpm_headers_matched=795,installed_headers_sha=sha(items['installed.tsv']),
        initial_verify_rows=40,unexplained_vs_earlier=0,rpm_verify_pass=False,pending_first_start_jobs=9,
        base_prechecks=99,runtime_file_checks=86,runtime_links=15,android_roots=3,android_matches=217,
        overlay_only_changes=13,new_mount_parser=1,guard_old_kernel_refused=True,home_override_refusals=2,
        previous_reproducible_config=CONFIG,new_policy_config=CANDIDATE,policy_files=41,config_withdrawn=True,
        upgraded_components=4,rollback=steps,real_lxc_init_started=False,fixture_services_started=0,
        init_sha256=profile['updated'],device_candidate_installed=False,boot_candidate_executed=False,
        old_key_missing='47394f23',negative_receipts=rejected,stable_processes=7,audio=11,
        persistent_files_written=False,temporary_cache_removed=True,physical_rollback=False,release_accepted=False)
if __name__=='__main__':
    print(json.dumps(verify(Path(sys.argv[1]).absolute()),sort_keys=True,indent=2))
