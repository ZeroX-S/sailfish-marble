#!/usr/bin/env python3
"""Check exact overlays, trigger reachability and both stopped configuration trials."""
import json,re,sys,runpy,collections
from pathlib import Path
from candidate import (derive,verify_graph,service_map,extra,KEEP_ORDER,RESTART,POST,HEALTH,START,
                       INIT,MANAGERS,HALIUM,DEDICATED,BASE,BLOCKED)
from rules import need,sha,here,BOOT,sections
from plan import BASE as RUNNING,PREFIX,CONF,CODEC_PIN,CODEC
from analyze import exact
from stage import build,make
tests=runpy.run_path(str(here/'verify-health.py'))

def view(s,keys):
    n=len(keys)
    need(n in (37,41),'unexpected file count')
    if n==41:exact(s,'telecom=verified|declarations=4|property_starts=0')
    tests['process'](s)
    tests['repeated'](s,PREFIX+'  /usr/share/marble-halium/android.conf',RUNNING+'  '+CONF,
        CODEC_PIN+'  '+CODEC,'display=4|errors=0',
        *[f'owner={key}|MainPID={pid}|NRestarts=0|ActiveState=active|' for key,pid in [
        ('droid-hal-init',1417),('marble-halium-camera',8789),('marble-official-gnss',12840),
        ('marble-halium-sensor-hal',2806),('marble-halium-modem',1659),
        ('marble-halium-hwc2-session',0),('marble-halium-audio-prepare',0)]])
    exact(s,'inventory=217|exact=1|framework_executables=0|recovery_executable=0|poweroff_executable=1',
        'isolation=private|net=lo|tmpfs_mib=4|cpu=0|execute_rc=0','old.conf: OK',
        'read_config=old.conf|state=STOPPED','read_config=proposed.conf|state=STOPPED','malformed=refused',
        f'checked={n}|readonly={n}|health_declaration=present|slot_request=0',
        f'restored={n}|copies_match=1|private_mounts=0',f'drift=refused|restored={n}',
        'cleanup=0|guest_started=0|host_config_changed=0')
    need(s.splitlines()[-1].startswith('phone_probe_exit=0|log=handoff-rollback'),'probe result')
    run=tests['one'](s,r'^run=(mbl-bind2[.]\w+)$')
    seq=[f'bound={i}|{f}' for i,f in enumerate(keys,1)]
    need([ln for ln in s.splitlines() if ln.startswith(('bound=','reverted='))]==
         seq+[ln.replace('bound=','reverted=') for ln in seq[::-1]],'rollback order')
    need(s.index(f'bound={n}|')<s.index(f'checked={n}|')<s.index(f'reverted={n}|')<s.index('drift=refused'),'phase ordering')
    return run
def impact(d,orig,patches):
    """Conservative, finite set of named service edges in the recorded launch paths.
    Not a substitute for starting Android. No inference for unknown ctl.* requests.
    """
    reg,_=service_map(orig|patches)
    old,_=service_map(orig)
    addon=extra(d)
    live=next((d.parent/'android-init-20261219').glob('init-catalog-*.log')).read_text()
    states=dict(x[4:].split('|') for x in live.splitlines() if x.startswith('svc='))
    current=reg|addon
    late=['hal','core','main','late_start']
    old_unknown={k for k,v in (old|addon).items() if not v['disabled'] and k not in states and set(v['classes'])&set(late)}
    early={k for k,v in current.items() if 'early_hal' in v['classes'] and not v['disabled']}
    need(early==set(RESTART['early_hal']),'actual early class')
    need('statsd' in old_unknown and 'vendor_flash_recovery' in old_unknown and 'poweroffm64' in old_unknown,'unreviewed path')
    files=orig|patches
    closures=collections.defaultdict(list)
    hazards=[]
    for path,n,header,actions in sections({k:v for k,v in files.items() if k!=POST}):
        for num,row in actions:
            if not row:continue
            if header[0]=='service':
                if row[0]!='onrestart':continue
                row=row[1:]
                reason='restart:'+header[1]
            elif header[0]=='on':
                reason=header[1]
            else:continue
            if row[0] in ('start','restart','exec_start','enable','trigger','class_start','class_start_post_data','class_restart'):
                closures[reason].append((row[0],row[1]))
            if row[0] in ('exec','exec_background','insmod') and any(v in ['bootctl','/system/bin/bootctl','/vendor/bin/install-recovery.sh','/vendor/bin/poweroffm64','/vendor/bin/ffu'] for v in row):
                hazards.append((path,num))
    need(not hazards and not closures.get('charger'),'forbidden path')
    need([s for cmd,s in closures['late-init'] if cmd=='trigger']==KEEP_ORDER,'late-init')
    work=['early-init','init','late-init','nonencrypted','charger','property:sys.boot_completed=1']
    checked=set();opens=set();class_starts=set()
    while work:
        node=work.pop()
        if node in checked:continue
        checked.add(node)
        for cmd,key in closures[node]:
            if cmd=='trigger':
                work.append(key)
            elif cmd=='class_start':
                class_starts.add(key)
                opens.update(k for k,v in current.items() if key in v['classes'] and not v['disabled'])
            elif cmd in ('class_restart','class_start_post_data'):raise ValueError(cmd)
            else:opens.add(key)
    # Include explicit recovery actions of the three Binder managers plus
    # failure actions of the known running services.
    cascade={k for k,v in states.items() if v=='running'}
    handled=set()
    while cascade-handled:
        parent=sorted(cascade-handled)[0];handled.add(parent)
        for cmd,k in closures['restart:'+parent]:
            need(cmd in ('restart','start','exec_start','enable'),'unreviewed restart')
            cascade.add(k)
    need(not (opens & BLOCKED) and not (cascade & BLOCKED),'reachable role')
    need(not (opens & old_unknown) and not (cascade & old_unknown),'new class fanout')
    need(not (checked&{'boot','zygote-start','early-boot','load_bpf_programs'}),'framework trigger')
    need('health-hal-2-1' not in opens and 'health-hal-2-1' not in cascade,'health is not demand-only')
    need(not any(c in ('class_start_post_data','class_restart') for b in closures.values() for c,k in b),'broad start')
    for name in ['vendor.qti.hardware.display.allocator','vendor.qti.hardware.display.composer','vendor.bluetooth-1-0-qti','media.swcodec','vendor.media.omx']:
        need(name in cascade and current[name]['exe']==(old|addon)[name]['exe'],name)
    return dict(early=sorted(early),class_start=sorted(class_starts),triggers=sorted(checked),
        launch_names=sorted(opens),restart_reached=sorted(cascade),old_unobserved=len(old_unknown),
        reached_from_known_paths=sorted((cascade|opens)&old_unknown),
        other_properties=sorted(k for k in closures if k.startswith('property:') and k not in checked),
        coverage='selected events and known service restart paths only')
def validate(d,orig,patches,config):
    verify_graph(d,orig,patches)
    baseline,expected,_=derive(d)
    need(orig==baseline and patches==expected,'unexpected policy or input')
    keys=sorted(patches)
    entries=config.decode().splitlines()
    need(entries==[f'lxc.mount.entry = {BASE}/{k} {k} none bind,ro 0 0' for k in keys],'coverage and read-only mounts')
    need(all(len(k)<180 for k in keys),'paths')
    return impact(d,orig,patches)
def verify(d):
    items,report=make(d)
    orig,patches,conf=derive(d)
    state=validate(d,orig,patches,items['scope.conf'])
    packed,script=build(d)
    need(packed==(d/'policy1.tar').read_bytes() and sha(packed)=='4cf9ea0cd1e664066e45f5e06a043dac9bdd8999f75aa4d03ae6d3f136f8190b','packet')
    need(script==(d/'policy1.sh').read_text(),'entry')
    runs=[]
    for n in [1,2]:
        log,=d.glob(f'handoff-rollback{n}-*.log')
        s=log.read_text()
        need(s.endswith('phone_probe_exit=0|log='+log.name+'\n'),'log identity')
        runs.append(view(s,sorted(patches)))
    need(len(set(runs))==2,'same trial')
    bad=0
    for needle in ['inventory=217','old.conf: OK','state=STOPPED','malformed=refused','guest_started=0','host_config_changed=0',
        'boot='+BOOT,'display=4','process=pulseaudio','MainPID=1417','reverted=1|','bound=37|','slot_request=0','readonly=37',
        'copies_match=1','cleanup=0','private_mounts=0','drift=refused','phone_probe_exit=0']:
        need(needle in s,needle)
        try:view(s.replace(needle,'reject',1),sorted(patches))
        except ValueError:bad+=1
        else:raise ValueError(needle)
    for k in patches:
        modified=dict(patches);del modified[k]
        try:validate(d,orig,modified,items['scope.conf'])
        except (ValueError,KeyError):bad+=1
        else:raise ValueError(k)
    for cfg in [items['scope.conf'].replace(b'bind,ro',b'bind,rw',1),items['scope.conf']+b'lxc.cgroup.devices.allow = b *:* rwm\n']:
        try:validate(d,orig,patches,cfg)
        except ValueError:bad+=1
        else:raise ValueError('unsafe mount accepted')
    for label,more in [('charger','start poweroffm64'),('boot','class_start main'),('post-fs-data','start vendor.ipacm'),('early-boot','start zygote')]:
        badrc=patches[INIT]+f'\non {label}\n    {more}\n'.encode()
        try:verify_graph(d,orig,patches|{INIT:badrc})
        except ValueError:bad+=1
        else:raise ValueError(label)
    return dict(boot=BOOT,policy_revision=2,private_trials=runs,read_only_mounts_per_trial=37,
        files_checked=report['inputs'],additional_apex_services=report['addon_services'],
        service_definitions_retained=report['existing_services_preserved'],class_audit=state,
        health_declaration=report['health_template'],negative_cases=bad,ran_android_init=False,
        production_changed=False,physical_boot_verified=False,framework_tested=False,release_ready=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
