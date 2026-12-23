#!/usr/bin/env python3
"""Correlate the existing systemd receipt with the Android wait and offline hold."""
from assemble import *
LOGS=[('confirm-hold1-20261219-094141.log','9d6c72df47fc083e65ef12bc3a0fa77cbc0e7858cea83abde1106987fb3be14b'),
      ('confirm-hold2-20261219-094147.log','431294d8232408654cfd546b5ee5ea60633cb91aae814c40c8cba6eeb0e4678d')]
def once(s,*items):
    for item in items:need(s.splitlines().count(item)==1,item)
def single(s,expr):
    result=re.findall(expr,s,re.M)
    need(len(result)==1,expr)
    return result[0]
def identity(s):
    once(s,UNIT_SHA+'  '+PATH,CLIENT_SHA+'  '+CLIENT,'FragmentPath='+PATH,'NeedDaemonReload=no',
        'DropInPaths=','UnitFileState=enabled','ConditionResult=yes','clicks=100',
        'process=lipstick|pid=14607|start=4401','process=pulseaudio|pid=14539|start=4396',
        'end='+BOOT+'|lxc=1445')
    need(set(single(s,r'^Requisite=(.+)$').split())=={'graphical.target','marble-halium-hwc2-session.service'},'ordering')
    need(s.count('adaptation-marble-halium-official-std-0.1-19.aarch64')==2,'package ownership')
    units={}
    for name,fields in re.findall(r'^unit=([^|]+)\|(.*)\|$',s,re.M):
        need(name not in units,name)
        units[name]=dict(v.split('=',1) for v in fields.split('|'))
    mark=units[U]
    need(mark['ExecMainStatus']=='0' and mark['Result']=='success' and mark['NRestarts']=='0','existing unit')
    need(units['droid-hal-init.service']['MainPID']=='1417','host init')
    receipt=int(single(s,r'^entry=([0-9]+\.[0-9]{6})\|marble_ab=already-successful\|slot=a\|prio=3\|active=1\|tries=7\|successful=1\|unbootable=0\|primary_crc32=pass\|backup_crc32=pass$').replace('.',''))
    ready=[int(units[k]['ActiveEnterTimestampMonotonic']) for k in ['droid-hal-init.service','marble-halium-hwc2-session.service','graphical.target']]
    start,end=(int(mark['ExecMain'+k+'TimestampMonotonic']) for k in ('Start','Exit'))
    need(ready[0]<ready[1]<ready[2]<=start<=receipt<=end,'chronology')
    return dict(host_unit_us=ready[0],graphics_us=ready[1],graphical_target_us=ready[2],confirm_start_us=start,
        log_us=receipt,confirm_exit_us=end,result='already-successful',clock_ticks_per_second=100)
def check_trial(s):
    begin=single(s,r'^run=(mbl-hold\.\w{8})$')
    start,test=s.split('run='+begin+'\n')
    common='boot='+BOOT+'|android=1445'
    case,post=test.split(common+'\n')
    before=start.splitlines()[1:-1]
    need(before[0]==common and [common]+post.splitlines()[:-1]==before,'live system changed')
    need(post.endswith('cleanup=0|service_change=0\n'),'cleanup')
    once(start,'NRestarts=0','ExecMainStartTimestampMonotonic=50604443','ActiveState=active','DropInPaths=',
         UNIT_SHA+'  '+PATH)
    need(len(set(re.findall(r'^process=[a-z_-]+\|pid=\d+\|start=\d+$',start,re.M)))==7,'pid set')
    expected=['/usr/lib/systemd/libsystemd-shared-238.so: OK','limits=cpu0|nice=19|ram_mib=12|network=lo',
        'view=private|sysfs=0|block_devices=0|proc=0|slot_program=0|manager=0',
        'condition=ConditionPathExists|negate=0|path=/|result=1']
    held='condition=ConditionPathExists|negate=1|path=/|result=0'
    expected.append(held)
    status='|unit_sha256=verified|wants=preserved|path='+MARK[1:]
    same='hold=retained'+status
    bad='override content unexpected unexpected unexpected dropin digest link active'.split()
    for role in ['upgrade','fresh']:
        expected.extend(['begin='+role,'file_replay='+('old' if role=='upgrade' else 'new'),
            'negative=missing','hold=created'+status,same,held,same])
        if role=='upgrade':expected.extend(['file_replay=new',same,held])
        expected.extend('negative='+flag for flag in bad)
        if role=='upgrade':expected.append('file_replay=old')
        expected.extend([same,held,'negative=missing','restored='+role+'|trial_files=0|service_runs=0|slot_program=absent'])
    need(case.splitlines()==expected,'condition or transaction order')
    return begin
def audit(d):
    initial=checked(d/'confirm-state-20261219-093535.log','c03aee8171fb133d4cc38755d0f0c461b2bbf0afd2eaead3fbfab3a5876d61fe').decode()
    final=checked(d/'confirm-final-20261219-094315.log','55291eef0da89d59cc4f5a0d09c5f7cb60a98d033b0a72be9f0195a05b99204e').decode()
    tools=checked(d/'confirm-tools-20261219-093601.log','698b3475dc19b2192580d5791ad51bbe2c205ea851a018436ba42f01273a563e').decode()
    once(tools,'systemd 238',PATH+'|regular file|0:0:644',LINK+'|symbolic link|0:0:777','../'+U)
    state=identity(initial)
    need(identity(final)==state,'new activation')
    once(final,'confirm_cleanup=scratch-absent|mounts-absent|system-dropin-absent','screen=4|temperature=316',
        'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    need(len(set(re.findall(r'^([-.a-z0-9]+[.]ko): OK$',final,re.M)))==6,'audio')
    report=json.loads((d.parent/'integration-20261219/boot-readiness-progress.json').read_text())
    need(not report['ready'] and report['boot']==BOOT and report['android']['post_data_chains']==[[[90,1540,114,1561]]]*4,'pending jobs')
    need(state['confirm_start_us']>1561*10000,'job timing')
    # Use service-manager monotonic times for the service order. Kernel start
    # ticks can include sleep, so confirm suspension did not occur in this boot.
    once((d.parent/'integration-20261219/post-current.log').read_text(),'boot='+BOOT,'/sys/power/suspend_stats/success=0')
    layout=json.loads((d/'held-layout.json').read_text())
    need(layout['exceptions_rolled_back']==layout['injected_exceptions']==34 and not layout['full_root_tested'],'layout')
    need(layout['late_conflict_refused'] and layout['rollbacks']==2 and len(layout['preflight_rejections'])==27,'conflicts')
    need(layout['slot_service']==UNIT_SHA and layout['initial_policy_paths']==20,'real fixture')
    stage=HERE.parent/'standalone/stage.py'
    need(sha(stage.read_bytes())+'  stage.py' in (stage.parent/'inspect-view.sh').read_text().splitlines(),'stage handoff')
    build=d/'build1'
    log=checked(build/'build.log','3f375ea37d206763b8d5979cf63b7ae67ff6636dbc664c528d5237bdaab6b5c7').decode()
    once(log,'boot='+BOOT,'end='+BOOT,'scope=tmpfs|cpu=0|jobs=1|units=1|vmem_kib=155648|caps=0|slot_binary=absent',
        '/usr/lib/systemd/libsystemd-shared-238.so: OK','condition=ConditionPathExists|negate=0|path=/|result=1',
        'condition=ConditionPathExists|negate=1|path=/|result=0','private_build_cleaned=yes|rc=0',BINARY+'  condition','exit=0')
    source=checked(build/'inputs.sha256','daf0c9b7ccb2d9be6c956f25c154c377e2d1d4e9d0f256b4b3d9dc8110e0bc2f').decode()
    for n,file in [('source/condition.c',HERE/'condition.c'),('compile.sh',HERE/'compile.sh'),('inside.sh',build/'inside.sh')]:
        once(source,sha(file.read_bytes())+'  '+n)
    need((build/'compile.sh').read_bytes()==(HERE/'compile.sh').read_bytes(),'compile step')
    count=0;runs=[]
    for i,(name,pin) in enumerate(LOGS,1):
        folder=d/f'trial{i}'
        payload=checked(folder/'files.tar','8a90865b80d986672641297ab0a9b3497b1b78cee648e13fb428444c6efb65ae')
        expected={k:(HERE/k).read_bytes() for k in ['protect.sh','view.sh','test.sh']}
        expected.update({k:(folder/k).read_bytes() for k in ['original.conf','old.service','new.service']})
        expected['condition']=checked(build/'condition',BINARY)
        need(sha(expected['old.service'])==sha(expected['new.service'])==UNIT_SHA,'template')
        need(expected['original.conf']==b'[Unit]\nConditionPathExists=!/\n','offline hold')
        need(payload==pack(expected),'trial payload changed')
        need((folder/'wrapper.sh').read_text()==(HERE/'entry.sh').read_text().replace('ARCHIVE_SHA',sha(payload)),'wrapper')
        text=checked(folder/name,pin).decode()
        need((folder/'session.log').read_text()==text+'phone_probe_exit=0|log='+name+'\n','exit status')
        runs.append(check_trial(text))
        for token in ['condition=ConditionPathExists|negate=0','result=0','file_replay=old','file_replay=new',
            'hold=created','hold=retained','restored=fresh','restored=upgrade','service_runs=0','slot_program=0',
            'ExecMainStartTimestampMonotonic=50604443','cleanup=0','limits=cpu0','negative=link','negative=active','negative=dropin']:
            need(token in text,token)
            try:check_trial(text.replace(token,'REMOVED',1))
            except ValueError:count+=1
            else:raise ValueError('accepted missing '+token)
    need(len(set(runs))==2,'distinct trials')
    return dict(boot=BOOT,existing_service=state,trial_runs=runs,checks_rejected=44,altered_log_cases=count,
        unit_sha256=UNIT_SHA,condition_tests_on_staged_files=10,layout_interruptions=34,layout_preflight_cases=27,
        android_post_data_pid=90,bootctl_pid=114,trial_service_launched=False,slot_utility_invoked=False,
        full_root_validated=False,physical_rollback=False,automatic_confirmation_approved=False,audio=11)
if __name__=='__main__': print(json.dumps(audit(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
