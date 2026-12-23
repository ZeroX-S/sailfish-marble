"""Light replay of the phone records. Cannot initiate any remote operation."""
from material import *
from lab import inputs
from reconstruct import NEW_BOOT, NEW_FIT, NEW_INIT, PAIR, IMAGE, BOOTFILE, FITFILE

PIN={
    'volumes-20261219-151551.log':'bcc343c1436502544cb78bd6721b21972b61da1cbece794f48e3db1e1b020377',
    'arguments-20261219-151755.log':'dd4ea852c6b942c88b999b37294e4ff4bd2791d1bf22c1baafab02ccc8de4f2d',
    'capacity-20261219-151628.log':'e677bdb1a1dd79dfa9fedf91b7191b0730d60f9707d4655e94cdc1b4bef7e64b',
    'mapper-20261219-152249.log':'4510a83710bb5d1c73bfaa99877f7f8a25e2bd97705a23b7e6b2be5241ae8d25',
    'ram5/run.log':'69e98f89242a2537119a7c1634d6251c77761a7ec5569ef270b7b12506d77ff5',
    'ram6/run.log':'360c4fdcd3fd89e3b5abd0b245e570cb775139f3c75335164edd19ba51ad09d9',
    'pair-finish-20261219-152816.log':'329ecbcaf554010fdda42ca4b16232a6de21d92f3574ef51062752c69ca5a84c'}
RPMSTATE='4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3'
def one(s,pat):
    item,=re.findall('^'+pat+'$',s,re.M)
    return item

def observe(s):
    states=re.findall(r'^process=[\w-]+\|pid=\d+\|start=\d+$',s,re.M)
    need(len(states)==len(set(states))==7 and 'android=1445|state=RUNNING' in s,'runtime')
    need(s.startswith('boot='+OBSERVED+'|os=5.3.0.26|kernel=7.2.8|board=marble\n') and 'end='+OBSERVED in s,'platform')
    need('screen=4|' in s and 'policy_paths=0\n' in s and 'adaptation-marble-native-aw88263s-0.1-11.aarch64\n' in s,'baseline')
    parts={k:tuple(map(int,(a,n,b))) for k,a,n,b in re.findall(
        r'^part=(\w+)\|name=\w+\|start=(\d+)\|sectors=(\d+)\|logical=(\d+)$',s,re.M)}
    need(parts=={'userdata':(24858624,470183896,4096),'boot_a':(1050672,393216,4096),
                 'boot_b':(3117104,393216,4096)},'partition map')
    lv={k:int(v) for k,v in re.findall(r'^lv=sailfish-(\w+)\|node=dm-\d+\|slaves=1\|sectors=(\d+)\|ro=0$',s,re.M)}
    need(lv=={'root':25165824,'home':445014016},'LV map')
    sectors=parts['userdata'][1]-sum(lv.values())
    need(sectors==4056 and parts['boot_a'][0]//8==0x20106 and parts['boot_a'][1]//8==0xc000,'limits')
    return states,sectors*512

def phone_run(s,states):
    need(s.count('boot='+OBSERVED+'\n')==2 and s.count('SHA256SUMS: OK\n')==1,'boot')
    run=one(s,r'run=(mbl-pair9[.]\w{8})')
    proc=re.findall(r'^process=[\w-]+\|pid=\d+\|start=\d+$',s,re.M)
    need(len(proc)==12 and proc[:6]==proc[6:] and len(set(proc))==6 and set(proc)<set(states),'process continuity')
    need('scope=ram|cpu=0|nice=19|net=lo|tmpfs=16|devices=0|live_mounts=0|systemd=absent\n' in s,'namespace')
    need(s.endswith("clean=0|service_change=0|device_boot=0\nod: can't skip past end of combined input\nexit=0\n"),'cleanup')
    need('tmpfs_gone=1|service_start=0|init_called=0\n' in s and 'controls=86|links=15|clean=1|mounted=0\n' in s,'scope')
    cases=re.findall(r'^test=([^|]+)\|rc=(\d+)$',s,re.M)
    need(len(cases)==len(dict(cases))==44 and {k for k,n in cases if n=='0'}==
         {'valid','clean','cmdline','restored','overlay-first','overlay-second'},'test accounting')
    for k,v in {'missing-hold':'12','symlink-parent':'11','hardlinked':'13','unexpected-service.d':'20',
                'altered-SHA256SUMS':'14','altered-90-marble-ir-quarantine.conf':'14',
                'unmasked':'15','home':'18','args-charge':'1','stale-dt':'1','replay':'1','short':'1'}.items():
        need(dict(cases).get(k)==v,k)
    for mode in ['first','second']:
        for line in [f'execute={mode}|raw_denied=126|root_awk=original,candidate|runtime_loader_verify=0|systemd_started=0',
                     f'view={mode}|type=overlay|isolated=1|discard_previous=1|access_x=1|lower_unchanged=1',
                     f'discard={mode}|lower_detached=1|upper_detached=1|overlay_gone=1']:
            need(s.splitlines().count(line)==1,line)
    return run,cases

def verify(d):
    w=work(d)
    observations={k:checked(d/k,h).decode() for k,h in PIN.items()}
    first,args,cap,mapper,run5,run6,end=observations.values()
    states,left=observe(first)
    need(observe(end)==(states,left) and 'observed_os_packages='+RPMSTATE in end,'final state')
    need('temporary=absent|mounts=absent|trial_root=absent|production_policy=absent' in end,'residue')
    need(len(re.findall(r'^\S+\.ko: OK$',end,re.M))==6 and
         'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607' in end,'audio')
    for s in [args,cap,mapper]:
        need(s.startswith('boot='+OBSERVED+'\n') and s.endswith('end='+OBSERVED+'\n'),'boot')
    need(PROC_ORIG+'  /proc/cmdline' in args and DT_ORIG+'  /proc/device-tree/chosen/bootargs' in args and
         args.count('tokens=26|policy=0|separator=0')==2,'old arguments')
    available,block=map(int,one(cap,r'space=/\|kind=[^|]+\|blocks=\d+\|available=(\d+)\|block=(\d+)\|inodes=\d+'))
    need('trial_directory=absent' in cap and 'CONFIG_OVERLAY_FS=m' in cap,'live availability')
    need('geometry=verified|mappings=2|opened=0|mounts=0' in mapper and
         'path=/dev/mapper/sailfish-root|rdev=fc:0' in mapper and 'path=/dev/mapper/sailfish-home|rdev=fc:1' in mapper,'raw LV aliases')
    need((d/'volume-check.sh').read_bytes()==(HERE/'volume.sh').read_bytes()+(HERE/'volume-check.sh').read_bytes(),'volume probe')
    need((d/'post.sh').read_bytes()==(HERE/'inventory.sh').read_bytes()+(HERE/'post.sh').read_bytes()+
         (HERE.parents[2]/'parity/probe-preserved-audio11.sh').read_bytes(),'post probe')
    x,a=phone_run(run5,states);y,b=phone_run(run6,states)
    need(x!=y and a==b,'repeat')
    cmd,items=inputs(d)
    for run in ['ram5','ram6']:
        path=d/run
        need((path/'invoke.sh').read_text()==cmd,'transaction')
        for key in ['view.sh','lab.sh','guard','SHA256SUMS']:need((path/key).read_bytes()==items[key],key)
        length,elapsed=one((path/'transfer.log').read_text(),r'archive_bytes=(\d+)\|seconds=([\d.]+)\|rate_limit=1048576')
        need(int(length)==4495360 and int(length)/float(elapsed)<1048576,'transport rate')
    need(sha(items['init.preview'])==NEW_INIT and items['init.preview'].count(items['guard'])==1,'trial pin')
    archived=json.loads(checked(d/'archive.json','bbdbb1d71195ec93fca1b42b7dd9f2b1248bec7cceb137132f12cb3277dd8ab3'))
    reverse=json.loads(checked(d/'reconstructed.json','4d5e10d1d9d4ed26a65085c72a14553b9f0528a80875d679ac95f58a6968f1e8'))
    reco=reverse['old']
    need(reverse['byte_match'] and reverse['temp_removed'] and reco['boot']==PAIR and reco['fit']==IMAGE and
         not reverse['current_partition_restored'],'inverse')
    for stage in ('pair1','pair2'):
        report=json.loads((d/stage/'report.json').read_text())
        need(report==archived['pair'] and report['boot']==NEW_BOOT and report['fit']==NEW_FIT,'pair')
        for f,size in [(BOOTFILE,34607104),(FITFILE,33557032)]:
            p=d/stage/f
            need(not p.is_symlink() and p.is_file() and p.stat().st_size==size,'archive size')
    need(report['cmdline']==sha(items['cmdline']) and report['init']==NEW_INIT and report['policy_enabled'],'boot input')
    records=json.loads(checked(w/'init-runtime-20261219/verified-joint.json','b98f1766a65e0c857dd225e22d0d7927a52a52356c725eb8e6871db3eb6e030a'))
    need(records['rpm']==POLICY and records['headers']==798 and records['restored']==[795,754] and not records['post']['ready'],'policy')
    history=checked(w/'rescue-20261219/slots02.log','268fd8c5301049663b2cab45188ded4bc688ae2ef02e473b0ded22d3ff7208bd').decode()
    need('boot='+OBSERVED in history and 'boot_a=known|prefix=34607104|pair=audio11-runtime' in history,'earlier A')
    bad=0
    for fn,s in [(phone_run,run5),(phone_run,run6)]:
        for tag in ['boot='+OBSERVED,'process=lipstick','SHA256SUMS: OK','test=home|rc=18','test=missing-hold|rc=12',
                    'test=overlay-first|rc=0','discard=first','execute=second','test=stale-dt|rc=1','clean=0','exit=0']:
            try:fn(s.replace(tag,'-',1),states)
            except ValueError:bad+=1
            else:raise ValueError('spoiled result passed '+tag)
    return dict(boot=OBSERVED,kernel='7.2.8',candidate='7.2.8-marble-hadk2',policy=POLICY,manifest=BIND,
                trial_boot=NEW_BOOT,trial_fit=NEW_FIT,old_boot=PAIR,old_fit=IMAGE,read_from='boot_a',
                transient_overlay_runs=4,fixture_passes=2,runs=[x,y],raw_exec_denials=4,loader_verifications=4,
                checks_per_run=len(a),rejected_per_run=sum(rc!='0' for _,rc in a),damaged_receipts_rejected=bad,
                volumes_checked=2,partition_minus_lvs_bytes=left,root_available_bytes=available*block,
                release_approved=False,production_activation=False,complete_system_root=False,
                physical_restore=False,flash=False,reboot=False,real_ext4_mount=False,
                stable_services=len(states),audio=11,production_packages=RPMSTATE,production_policy_active=False)
if __name__=='__main__':
    print(json.dumps(verify(Path(sys.argv[1]).absolute()),indent=2,sort_keys=True))
