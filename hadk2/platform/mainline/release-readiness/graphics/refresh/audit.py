#!/usr/bin/env python3
"""Compare actual ARM64 logs with independent per-mode records and negative controls."""
from native import *
from board import BOOT,LIVE
from physical import history,display_files
ELF='fcbd737b41fcb563328379c47518af664897a7fab99e482725a9ca8ada5b445f'
def record(name,idx,mask):
    return (f'mode_name={name}\nbit_clk_rate=0\nsubmode_idx={idx}\npanel_mode_capabilities=1\ndsc_mode=1\n'
            f'topology=sde_singlepipe_dsc\nqsync_min_fps=0\nmdp_transfer_time_us=0\nallowed_mode_switch={mask}\n')
def sequence():
    dual=record('1080x2400x120vid',0,3)+record('1080x2400x60vid',1,3)
    fixed=record('1080x2400',0,1)
    return ('timings=120,60|board_combinations=16|enabled=1|field_mutations=26|side_effects=0\n'
        f'sde_bytes={len(dual)}\n{dual}legacy_bytes={len(fixed)}\n{fixed}'
        f'short_buffers={len(dual)+1}|partial_lists=0|allocation_failures=2\n'
        'round_trips=64|mode_prepares=192|injected_errors=114|recovered=114|default_extra_hs=0\n'
        'model=pass|hardware_calls=0\n')
def run_ok(log):
    seq=sequence()
    start,_,body=log.partition('pass=1\n')
    need(body.startswith(seq+'pass=2\n'+seq+'returned=rate-test\n'+ELF+'  rate-test\n'),'rate test passes')
    need(log.count('pass=')==2 and log.count('model=pass|')==2,'extra attempts')
    need(start.startswith('boot='+BOOT+'\n') and log.count('end='+BOOT+'\n')==1,'boot identity')
    need(all(log.splitlines().count(v)==1 for v in ('production_pid=7872','inputs.sha256: OK','input_archive=verified',
        'scope=display-rate-model|jobs=1|cpu=0|units=1|vmem_kib=155648|caps=0|device_nodes=4','13.5.0',
        'binary=checked|direct_privileged_calls=0|device_access_imports=0','final_pid=7872','private_build_cleaned=yes|rc=0',
        'exit=0')),'run receipt')
    need(log.endswith('exit=0\n') and log.count('AArch64')==1 and 'warning:' not in log and 'error:' not in log,'target')
    temp=[int(v) for v in re.findall(r'^(?:before_temp=|admission=idle\|cpu=0\|nice=19\|bat_deci_c=|after_temp=)(\d+)$',log,re.M)]
    need(len(temp)==3 and min(temp)>150 and max(temp)<350,'admission')
    return temp
def negative(log):
    n=0
    for key in ('mode_name=1080x2400x120vid','mode_name=1080x2400x60vid','submode_idx=1','allowed_mode_switch=3',
            'allowed_mode_switch=1','field_mutations=26','sde_bytes=363','short_buffers=364','recovered=114',
            'hardware_calls=0','default_extra_hs=0','cpu=0','after_temp=','end='+BOOT,'private_build_cleaned=yes',
            'exit=0',ELF,'pass=2','device_access_imports=0'):
        for case in (log.replace(key,'?',1),log.replace(key,'',1)):
            need(case!=log,'unexercised control')
            try:run_ok(case)
            except ValueError:n+=1
            else:raise ValueError('false positive: '+key)
    return n
def trial(d,n,files):
    folder=d/f'run{n}'
    manifest=(folder/'inputs.sha256').read_bytes()
    mapping={name:h for h,name in (line.split() for line in manifest.decode().splitlines())}
    ext,inner=scripts()
    need(ext.replace('MANIFEST_PIN',sha(manifest))==(folder/'invoke.sh').read_text(),'runner')
    files=dict(files,**{'inside.sh':inner.encode(),'compile.sh':(here/'compile.sh').read_bytes()})
    for name,b in files.items():
        p=folder/Path(name).name
        need(check(p,mapping[name])==b,'source: '+name)
    need({k:v for k,v in mapping.items() if k.startswith('tools/')}==TOOLS and len(mapping)==len(TOOLS)+len(files),'pinned RPMs')
    exe=check(folder/'rate-test',ELF)
    need(exe[:6]==b'\x7fELF\x02\x01' and int.from_bytes(exe[18:20],'little')==183,'ARM64')
    log=check(folder/'build.log',RUNS[n-1]).decode()
    transfer=(folder/'transfer.log').read_text()
    need((d/f'session{n}.log').read_text()==transfer+log+'\n','session log')
    elapsed=re.fullmatch(r'archive_bytes=50421760\|seconds=(\d+\.\d+)\|rate_limit=1048576\n',transfer)
    need(elapsed and float(elapsed[1])>=50421760/1048576,'paced transfer')
    return {'max_battery_deci_c':max(run_ok(log)),'transfer_seconds':float(elapsed[1]),
            'manifest':sha(manifest),'controls':negative(log)}

RUNS=['b2d9df325efba6c92a991e15d84f55bd00861a97717fc08689aee5aedb8a12c5',
      '760de3c3b4c2371ca9f3cee625ea30125f1bc70a59c396d2795522674f15e6d7']
PROBES={LIVE:'11c1b593f275ec12a4fdc0fde0c6d5cc4f835e214718d84fc0b79d6ac58aa473',
    'refresh-before-20261219-113650.log':'9c3fa3c5a0b10382a6276b49475f99c623fcbd74c4a15efaa308f335a782b7b8',
    'refresh-mid-20261219-113816.log':'073ca0ad78caaf52e3be47b42e9ddef09582bf8588a7df96ae572ba7f5196b59',
    'refresh-final-20261219-113935.log':'311542fdfdd38667b650d2838aae0af3a4e2c2d6fcd29581cf1aab7f41f6c323'}
def live(d):
    captures=[]
    stamps=[]
    for name,pin in PROBES.items():
        current=check(d/name,pin).decode()
        short=current.split('cleanup=confirmed')[0].splitlines()
        stamps.append(short.pop(1))
        captures.append(short)
    need(all(x==captures[0] for x in captures) and stamps==sorted(set(stamps)),'live readings')
    need('retained_display_lines=0|ahb=282' in short and 'socket=27:5340|failed=0' in short and
        'initial=4|brightness=0|max=4095' in short and 'final=4|brightness=0|gpu=suspended' in short and
        'dpms=Off' in short and 'process=lipstick|pid=14607|start=4401' in short and
        short[-1]=='end='+BOOT and len([x for x in short if x.startswith('process=')])==5,'session')
    need('cleanup=confirmed|temporary_files=0|instances=0' in current and current.count('.ko: OK')==6 and
         current.endswith('audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607\n'),'post')
    return {'times_utc':stamps,'processes_unchanged':5,'audio':11,'verified_modules':6,'retained_ahb':282,
            'bl_power':4,'failed_system_units':0,'gpu':'suspended','drm_modes':1,'temporary_files':0}
TOOLS={}
def audit(d):
    stamp=check(d.parent/'confirmation-20261219/build1/inputs.sha256','daf0c9b7ccb2d9be6c956f25c154c377e2d1d4e9d0f256b4b3d9dc8110e0bc2f')
    TOOLS.update({name:h for h,name in (x.split() for x in stamp.decode().splitlines()) if name.startswith('tools/')})
    need(len(TOOLS)==11,'tool list')
    panel=json.loads(check(d/'panel.json','f21ac575ad64250a9e2d14a6b54c2cf6675af845bf28b1e30e342da59048407f'))
    need(panel['boot_id']==BOOT and not panel['real_switch_observed'] and
         [x['vtotal'] for x in panel['planned']]==[4864,2432],'device scope')
    prior=json.loads(check(d/'physical.json','4cf16ac68721ced1dc007ed0ea6df4161714a6069f828c0f526e8900319f535c'))
    need(prior['prior']==history(d) and not prior['current_physical_sample'],'TE archives')
    times=[r['measured_us'] for r in prior['prior'].values()]
    sources=json.loads(check(d/'source.json','991779f98437a763ca1dcbf9cfed36755051ce396213b9996b7dba06d46e24b6'))
    need(sources['patch']==H and sources['reverse_matches_baseline'] and sources['modified']==driver(d)[1],'patch')
    files=inputs(d)
    need(sources['sources']=={k:sha(v) for k,v in files.items()},'extraction')
    runs=[trial(d,n,{'source/'+k:v for k,v in files.items()}) for n in (1,2)]
    need(runs[0]['manifest']==runs[1]['manifest']=='54842903294ab14714e49bc8a376f6631ee95a4aa6d3f8ada2d8f5b59154d6c7','repeat')
    return {'boot':BOOT,'history_boots':len(times),'historical_te_us':[min(times),max(times)],
       'live':live(d),'opt_in':False,'panel':'36 0d 0b','target_hz':[120,60],
       'physical_switch':False,'physical_scan_verified':False,'seamless_switch':False,
       'patch':H,'reversed_files':17,'dt_properties_restored':panel['tree']['returned_properties'],
       'dt_byte_identical_on_remove':panel['tree']['byte_identical_after_remove'],
       'runs':runs,'binary':ELF,'builds':len(runs),'model_passes':len(runs)*2,
       'model_round_trips':len(runs)*128,'model_recoveries':len(runs)*228,
       'negative_receipt_cases':sum(t['controls'] for t in runs),'real_hardware_commands':0,
       'built_kernel':False,'installed':False,'release_accepted':False}
if __name__=='__main__':
    print(json.dumps(audit(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
