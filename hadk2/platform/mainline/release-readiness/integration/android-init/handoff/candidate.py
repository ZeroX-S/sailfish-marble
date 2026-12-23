#!/usr/bin/env python3
"""Derive a hardware-container init overlay offline, for a private, stopped LXC test only."""
from rules import *
from plan import render,validate
from analyze import catalog,CATALOG
from pathlib import Path
import json,sys,os
BASE='/run/marble-halium/hardware-policy'
VENDOR='vendor/etc/init/'
SYSTEM='system/etc/init/'
# These are all current Android-init-owned services in the three classes,
# plus the APEX-provided software codec. No generic restarts of disabled HALs.
RESTART={
 'main':('vendor.media.omx','media.swcodec'),
 'hal':('vendor.bluetooth-1-0-qti','qseecom-service','vendor.qti.hardware.display.allocator',
        'vendor.qti.hardware.display.composer'),
 'early_hal':('system_suspend','vendor.atrace-hal-1-0','gatekeeper-1-0','vendor.keymaster-4-1',
              'vendor.keymint-qti','nqnfc_2_0_hal_service','qti_esepowermanager_service_1_1',
              'qteeconnector-hal-1-0','secureelement-hal_1_2')}
RETIRED={
 'vendor_flash_recovery.rc':'native recovery and slot control',
 'minidump.rc':'host crash and power handling',
 'ffu.rc':'no firmware update in Android container',
 'ddr_training.rc':'no hardware training in a userspace container',
 'ipa_fws.rc':'host IPA firmware',
 'ipacm-diag.rc':'host IPA diagnostics',
 'loc-launcher.rc':'Sailfish GNSS owner',
 'qcrilNrd.rc':'Sailfish modem owner',
 'netmgrd.rc':'Sailfish network owner',
 'init.charge_logger.rc':'Sailfish power state',
}
BLOCKED={'vendor.boot-hal-1-2','vendor.ipacm','vendor.ipacm-diag','zygote','zygote_secondary',
         'poweroffm64','minidump64','vendor_flash_recovery','charger','charge_logger','loc_launcher',
         'ffu_w','ffu_r','do_ddr_training','vendor.qcrild','vendor.qcrild2','vendor.qcrild3',
         'vendor.netmgrd',*DEDICATED.values()}
SKIP_TRIGGERS={'load_persist_props_action','load_bpf_programs','zygote-start','early-boot','boot'}
KEEP_ORDER=['early-fs','fs','post-fs','late-fs','post-fs-data','firmware_mounts_complete']
MANAGERS={SYSTEM+'hwservicemanager.rc',SYSTEM+'servicemanager.rc',VENDOR+'vndservicemanager.rc'}
# Restrict only specific deferred actions from the audited sources.
HOST_POST={'init.qti.display_boot.rc','init.time_daemon.rc','vendor.xiaomi.hardware.mimd@1.0-service.rc',
           'vendor.xiaomi.hardware.displayfeature@1.0-service.rc','vendor.xiaomi.hardware.micharge@1.0-service.rc',
           'recovery-persist.rc','clean_scratch_files.rc','bootstat.rc','slad.rc'}
def split_sections(data):
    """Preserve each original byte. Group an escaped trigger with the next line."""
    lines=data.decode().splitlines(keepends=True)
    starts=[i for i,line in enumerate(lines) if re.match(r'^(?:on|service|import)\s',line)]
    need(not any(re.match(r'^\s+(?:on|service|import)\s',line) for line in lines),'indented section header')
    yield [],''.join(lines[:starts[0] if starts else len(lines)])
    for a,b in zip(starts,starts[1:]+[len(lines)]):
        yield lines[a].split(),''.join(lines[a:b])
def inert_comment(data,reason):
    # Keep the notices and comments. Do not replace a service with a dummy.
    comments=[l for l in data.splitlines(keepends=True) if l.lstrip().startswith('#')]
    return ''.join(comments)+'\n# Marble Halium: '+reason+'.\n'
def change(k,blob):
    name=Path(k).name
    if k==SYSTEM+'hw/init.zygote64_32.rc':
        # Both app_process binaries are absent in this exact hardware GSI.
        return inert_comment(blob.decode(),'framework process binaries absent').encode()
    if k==HEALTH:return (here/'health-private.rc').read_bytes()
    if k.startswith(VENDOR) and name in RETIRED:
        return inert_comment(blob.decode(),RETIRED[name]).encode()
    out=[]
    for h,orig in split_sections(blob):
        text=orig
        if not h:out.append(text);continue
        if h[0]=='service':
            if k in MANAGERS:
                def expand(m):
                    return ''.join('    onrestart restart '+s+'\n' for s in RESTART[m[1]])
                text=re.sub(r'(?m)^[ \t]+onrestart class_restart (main|hal|early_hal)[ \t]*\n',expand,text)
            if h[1]=='charger' and k==HALIUM:
                text=inert_comment(orig,'charger mode belongs to Sailfish')
            if h[1] in ['vendor.qti.hardware.display.allocator','vendor.qti.hardware.display.composer']:
                # surfaceflinger/displayfeature and generic Android clients are
                # not the owners of this HWC2 instance. Keep allocation and compose.
                text=re.sub(r'(?m)^[ \t]+onrestart restart (surfaceflinger|vendor[.]displayfeature-hal-1-0|feature_enabler_client)\s*$', '',text)
        elif h[0]=='on':
            trigger=h[1]
            if k==INIT and trigger=='late-init':
                for label in SKIP_TRIGGERS:
                    line='    trigger '+label+'\n'
                    need(text.count(line)==1,line)
                    text=text.replace(line,'    # SFOS owns the '+label+' stage outside this container.\n')
            elif trigger in {'charger','nonencrypted','zygote-start'}:
                text=inert_comment(orig,'native host lifecycle')
            elif k==INIT and (trigger.startswith('property:vold.decrypt=trigger_') or trigger.startswith('userspace-reboot-')):
                text=inert_comment(orig,'no separate Android framework or user volume')
            elif trigger=='boot' and k==INIT:
                text=inert_comment(orig,'Android framework classes not used in this hardware container')
            elif trigger=='post-fs-data' and name in HOST_POST:
                if name=='slad.rc':
                    text=re.sub(r'(?m)^[ \t]+insmod /vendor/lib/modules/sla\.ko[ \t]*$', '',text)
                elif name=='bootstat.rc' and 'exec_background' not in text:pass
                else:text=inert_comment(orig,'no vendor post-data worker on this board')
            elif trigger=='property:sys.boot_completed=1' and (k==HALIUM or k.startswith(VENDOR)):
                text=inert_comment(orig,'host-controlled radio, inputs and power')
        out.append(text)
    return ''.join(out).encode()
def unchanged_stock(d):
    observed=snapshot(d)
    root=d.parent/'android-init-20261219'
    oldset,conf=old(root)
    earlier=render(oldset)
    validate(oldset,conf,earlier)
    observed[POST]=oldset[POST]
    return observed,earlier,conf
def derive(d):
    late=(d.parent/'android-init-20261219/init-late-20261219-083103.log').read_bytes()
    need(sha(late)=='e6ef112081402a4dcee08ccb58e4762ab557e246d84738c7439ecb4dd7277b5d','zygote snapshot')
    for bits in (32,64):need('not_executable=/system/bin/app_process'+str(bits) in late.decode().splitlines(),'different framework')
    orig,initial,conf=unchanged_stock(d)
    patches={}
    for k,data in orig.items():
        if k==POST or k in initial:updated=initial[k]
        else:updated=change(k,data)
        if data!=updated:
            need(k.startswith(('system/','vendor/')) and not k.startswith('system_ext/') and b'\x00' not in updated,k)
            patches[k]=updated
    return orig,patches,conf
def service_map(files):
    rules={};duplicates=[]
    for path,n,h,items in sections({k:v for k,v in files.items() if k!=POST}):
        if h[0]!='service':continue
        name=h[1];rows=[v for _,v in items]
        if name in rules:
            override=['override'] in rows
            duplicates.append((name,override))
            if not override:continue
        rules[name]=dict(path=path,exe=h[2],disabled=['disabled'] in rows,interfaces=[v[1:] for v in rows if v[0]=='interface'],
                         classes=next((v[1:] for v in rows if v[0]=='class'),['default']),body=rows)
    return rules,duplicates
def extra(d):
    data=(d/'extra-services-20261219-085442.log').read_bytes()
    need(sha(data)=='211f8f150ceb7e0604055dc60af6e7b22605e8aeaade36ea70ce793677d2445b','APEX rules')
    extra={}
    for row in data.decode().splitlines():
        if row.startswith('apex='):path=row[6:]
        if row.startswith('service '):
            k=row.split()[1];extra[k]=dict(path=path,exe=row.split()[2],classes=['default'],disabled=False)
        if row.startswith('class '):extra[k]['classes']=row.split()[1:]
        if row.startswith('disabled'):extra[k]['disabled']=True
    need(len(extra)==6 and extra['media.swcodec']['classes']==['main'],'APEX coverage')
    return extra
def verify_graph(d,original,overlay):
    allrc=original|overlay
    stock,dup=service_map(original)
    current,_=service_map(allrc)
    other=extra(d)
    need(not (set(current)&set(other)),'APEX collision')
    live=(d.parent/'android-init-20261219/init-catalog-20261219-082944.log').read_bytes()
    need(sha(live)==CATALOG,'init baseline')
    states=dict(row[4:].split('|') for row in live.decode().splitlines() if row.startswith('svc='))
    running={k for k,v in states.items() if v=='running'}
    need(len(running)==23 and running<=set(current)|set(other),'live services')
    for k in running-set(other):
        a=stock[k];b=current[k]
        need(a['exe']==b['exe'] and a['path']==b['path'] and a['interfaces']==b['interfaces'],k)
        def permanent(o):return [x for x in o['body'] if x[0]!='onrestart']
        need(permanent(a)==permanent(b),'ownership '+k)
    for cls,names in RESTART.items():
        nameset={n for n in running if cls in (current|other)[n]['classes']}
        need(nameset==set(names),(cls,nameset^set(names)))
    need(len(stock)==234 and len(dup)==5,'init declarations')
    need(all(current[n]['disabled'] and not current[n]['interfaces'] for n in DEDICATED.values()),'duplicate provider')
    need(not any(k in current for k in ('vendor.boot-hal-1-2','poweroffm64','vendor_flash_recovery','charger','ffu_w','ffu_r','loc_launcher')),'unowned role')
    need(b'bootctl' not in allrc[POST] and b'mark-boot-successful' not in allrc[POST],'slot request')
    health=current['health-hal-2-1']
    need(health['exe']=='/vendor/bin/hw/android.hardware.health@2.1-service' and health['disabled'] and
         health['interfaces']==[['android.hardware.health@2.1::IHealth','default'],['android.hardware.health@2.0::IHealth','default']] and
         health['body'][2:]==[['class','hal'],['disabled'],['oneshot'],['user','system'],['group','system']],'wrong health policy')
    need(allrc[HEALTH]==(here/'health-private.rc').read_bytes(),'IHealth template')
    need(allrc[START].startswith(b'# Native slot management only.'),'Boot HAL')
    trace=[];launch=[];classes=[];manager_restarts=[];static_post=[]
    for path,line,h,actions in sections({k:v for k,v in allrc.items() if k!=POST}):
        for i,raw in actions:
            cmd=raw[1:] if raw[0]=='onrestart' else raw
            if not cmd:continue
            if cmd[0] in ('class_start','class_start_post_data','class_restart'):
                need(h==['on','late-fs'] and cmd==['class_start','early_hal'] and path==INIT,(path,i))
                classes.append(cmd[1])
            if cmd[0]=='trigger':
                need(cmd[1] not in SKIP_TRIGGERS and cmd[1] not in ('nonencrypted','charger','userspace-reboot-fs-remount'),(path,i))
                if h==['on','late-init']:trace.append(cmd[1])
            if cmd[0] in ('start','restart','exec_start','enable','interface_start'):
                need(cmd[1] not in BLOCKED and not cmd[1].startswith(('update_verifier','vendor.qcrild')), (path,i,cmd[1]))
                if path in MANAGERS and raw[0]=='onrestart':manager_restarts.append([h[1],cmd[1]])
            if h[0]!='on':continue
            if h[1] in ('post-fs-data','charger','nonencrypted','property:sys.boot_completed=1'):
                if cmd[0] in ('exec','exec_start','exec_background','start','restart','insmod','enable'):
                    target=cmd[cmd.index('--')+1] if '--' in cmd else cmd[1]
                    static_post.append([path,h[1],cmd[0],target])
                    need(path in (INIT,HALIUM,SYSTEM+'logd.rc') or
                         (path==SYSTEM+'bootstat.rc' and target=='/system/bin/bootstat' and h[1]=='property:sys.boot_completed=1'),(path,i))
                    need('poweroff' not in target and 'recovery' not in target and 'bootctl' not in target,(path,i))
            if h[1]=='charger':raise ValueError('Android charger trigger')
            if h[1] in ('early-init','init','early-fs','fs','late-fs','post-fs','post-fs-data') and cmd[0] in ('start','exec_start','restart'):
                launch.append(cmd[1])
    need(trace==KEEP_ORDER and classes==['early_hal'],'handoff order')
    need(not (set(launch)&BLOCKED),'blocked service reachable')
    for manager,path in [('hwservicemanager',SYSTEM+'hwservicemanager.rc'),('servicemanager',SYSTEM+'servicemanager.rc'),('vndservicemanager',VENDOR+'vndservicemanager.rc')]:
        need(current[manager]['path']==path,manager)
        before=[cmd[2] for cmd in stock[manager]['body'] if cmd[:2]==['onrestart','class_restart']]
        named=[cmd[2] for cmd in stock[manager]['body'] if cmd[:2]==['onrestart','restart']]
        need([s for m,s in manager_restarts if m==manager]==named+[k for c in before for k in RESTART[c]],manager)
    need(allrc[HALIUM].count(b'    exec - root -- /system/bin/on-post-data.sh\n')==1 and
         b'    mkdir /data/vendor_de/0/fpdata 0700 system system' in allrc[HALIUM],'post handoff')
    need(sha(allrc[SYSTEM+'bpfloader.rc'])==sha(original[SYSTEM+'bpfloader.rc']),'framework job modified')
    return dict(inputs=len(original),standard_services=len(stock),addon_services=len(other),remaining_services=len(current),
                late_init=trace,class_start=classes,manager_named_actions=len(manager_restarts),
                existing_services_preserved=len(running),startup_calls=static_post,
                ota_in_container=False,slot_mark_in_container=False,health_on_demand=True,android_framework_started=False,
                stock_class_review=catalog(d.parent/'android-init-20261219')['property_counts'])
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    orig,patches,conf=derive(d)
    print(len(patches),sorted(Path(k).name for k in patches))
    print(verify_graph(d,orig,patches))
