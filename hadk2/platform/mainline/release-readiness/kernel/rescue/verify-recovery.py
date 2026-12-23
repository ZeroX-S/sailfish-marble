#!/usr/bin/env python3
"""Replay virtual host controls, root protection and two independent LVM rollback states."""
import json,re,runpy,sys
from pathlib import Path
here=Path(__file__).resolve().parent
rt=runpy.run_path(str(here/'roundtrip.py'))
usb=rt['usb'];v=rt['checks'];check=v['check'];exact=v['exact'];digest=v['digest'];contains=v['contains']
clean=usb['host_modules']['clean-fix']
def read(d,name):
    return (d/(name+'.log')).read_text()
def ok(s,host=True):
    for word in ('Kernel panic','qemu_timeout','error -71','BUG: ','Oops: ','WARNING: CPU:',
                 'block protection failed','host_carrier=timeout','no lease, failing','ssh-ed25519 ','unknown symbol'):
        check(word not in s,word)
    if host:
        for marker in ('host_module='+clean,'guest_kernel=7.2.8-marble-hadk2','rescue_lab_rc=0',
                       'composite=pass|acm=1|ecm=1','shell_pty=1','dhcp_server=live'):exact(s,marker)
        check('handoff=pass' not in s and 'host_trace=' not in s,'unexpected lab content')
def transport(s,n=1):
    ok(s)
    tokens=('dhcp_lease=192.168.231.2|interface=usb1','usb_data=pass|echo_replies=2',
            'guest_query=pass|boot_match=1','rescue_pty=pass','controlled_host=pass')
    for token in tokens:check(s.splitlines().count(token)==n,token)
    check(len(re.findall(r'^host_carrier=ready\|polls=\d+$',s,re.M))==n,'carrier count')
    check(s.count('udhcpd: sending ACK to 192.168.231.2')>=n,'server acknowledgements')
def forced(d):
    for tag in ('replay','broadcast'):
        base=d.parent/('usb-lab-20261219-'+tag)
        check(digest(base/'p2/offline-only.fit.bin')==v['pins']['p2'][1],'early control FIT')
        x=read(base,'check-noabi')
        contains(x,'reason=root-abi','sending OFFER','udhcpc: no lease, failing')
        check('controlled_host=pass' not in x,'unexpected control success')
    c=d.parent/'usb-lab-20261219-carrier'
    v['code'](c,'p3')
    contains(read(c,'check-wrong'),'host_carrier=timeout','NO-CARRIER','rescue_lab_rc=23')
    for module,h in usb['host_modules'].items():
        check(digest((d if module=='clean-fix' else c)/(module+'.ko'))==h,module)
    for i in range(1,19):
        s=read(c,f'trace-{i}')
        v['scenario'](s,'wrong')
        check('host_trace=' in s,'instrumented')
    for i in range(1,4):
        s=read(c,f'delay-{i}')
        for token in ('host_carrier=timeout','host_trace=SODWptUTX','rescue_lab_rc=23'):exact(s,token)
        check('dhcp_lease=' not in s and 'controlled_host=pass' not in s,'delayed failure')
    invalid=read(c,'delay-fix-2')
    exact(invalid,'host_trace=SODWptUTXWPc')
    check('rescue_pty=pass' not in invalid,'incomplete receipt')
    try:v['scenario'](invalid,'wrong')
    except ValueError as exc:check(str(exc)=='rescue_pty=pass','negative control')
    else:raise ValueError('incomplete receipt accepted')
    for i in (1,3,4,5,6):
        s=read(c,f'delay-fix-{i}')
        v['scenario'](s,'wrong')
        exact(s,'host_trace='+('SODUWPc' if i==5 else 'SODWptUTXWPc'))
    for i in ('1','2','3b'):v['scenario'](read(c,'fix-'+i),'wrong')
    return dict(delayed_unfixed_losses=3,matched_delayed_passes=4,coalesced_passes=1,
                incomplete_receipts_rejected=1,unforced_fixed_passes=3,
                unforced_trace_passes=18,host_kernel_only=True)
def regular(s,revised):
    ok(s,False)
    check('rescue-enter' not in s and 'dummy_hcd' not in s and 'dummy_udc' not in s,'fixture leak')
    for msg in ('guest_kernel=7.2.8-marble-hadk2','guest_assert_rc=0',
                'integrated_qemu=verified|packages=795|kernel_modules=1393|mce_pm=available|suspend_requested=0',
                'handoff=pass|vg=sailfish|lv=root|sda33=userdata|pid1=systemd|sfos=5.3.0.26'):exact(s,msg)
    for token in ("qemu_memory=('normal',)|fd_count=2",'/usr/lib64/mce/modules/marble-mempsi.so: OK'):
        check(s.splitlines().count(token)==int(revised),token)
def protection(s,bit):
    exact(s,'protected=/dev/sda33|ro=1')
    exact(s,'protected=/dev/mapper/sailfish-root|ro=1')
    for key in ('home','previous'):exact(s,'protected=/dev/mapper/sailfish-'+key+'|ro='+bit)
def suite(d):
    report=v['code'](d,'p4')
    for case in v['reasons']:
        s=read(d,'check-'+case)
        v['scenario'](s,case)
        transport(s)
        if case=='badabi':protection(s,'1')
    s=read(d,'check-reconnect')
    transport(s,3)
    numbers=re.findall(r'^enumeration=[12]\|devnum=(\d+)$',s,re.M)
    check(len(numbers)==len(set(numbers))==2,'enumeration')
    for i in (1,2):
        exact(s,f'replug={i}|acm=1|ecm=1|servers_unchanged=1')
        contains(s,'unplug='+str(i)+'|state=')
    normal=json.loads((d/'normal4/report.json').read_text())
    check(normal['fit']==report['fit']==rt['fit_sha'] and normal['ramdisk']==report['initramfs'],'boot identity')
    check(normal['fs']==rt['base'] and normal['handoffs']==2 and normal['test_target'] and not normal['physical'],'lab target')
    for i in range(2):regular(read(d,'normal4/normal'+str(i)),True)
    return dict(fit=report['fit'],boot=report['boot'],ramdisk=report['initramfs'],early_modules=report['modules_preserved'],
                fault_scenarios=len(v['reasons']),rebinds=len(numbers),sessions=15,normal_boots=2,virtual_host_module=clean)
def recover_check(s,mode,home):
    transport(s)
    reason='root-lv-missing' if mode=='gap' else 'root-abi-digest'
    exact(s,'reason='+reason)
    check(s.count('marble-lvm2: rescue-enter reason='+reason+'\n')==1,'kernel recovery reason')
    for name in ('home','previous'):exact(s,'protected=/dev/mapper/sailfish-'+name+'|ro=1')
    exact(s,'protected=/dev/sda33|ro=1')
    if mode=='gap':
        check('protected=/dev/mapper/sailfish-root' not in s,'unexpected root LV')
        check('Renamed "root" to "rejected"' not in s,'wrong transaction')
    else:
        exact(s,'protected=/dev/mapper/sailfish-root|ro=1')
        contains(s,'Renamed "root" to "rejected"')
    m=('disk_guard=pass|qemu=1|scsi=6GiB|logical=4096|partition=33','rollback_preflight='+mode+'|protected=4',
       'home_verified='+home,'validated_previous='+rt['old'],'rollback_committed='+mode+'|root=restored|pv=ro',
       'authenticated_rollback=pass','rescue_lab_rc=0')
    for token in m:exact(s,token)
    check([s.index(x) for x in m]==sorted(s.index(x) for x in m),'out of order')
    check(s.index(m[3])<s.index('Renamed "previous" to "root"')<s.index(m[4]),'restore order')
    if mode=='damage':check(s.index(m[3])<s.index('Renamed "root" to "rejected"')<s.index('Renamed "previous" to "root"'),'quarantine')
def roundtrip(d,run):
    out=d/run
    sequence=('install','prior','stage','gap','recover-gap','after-gap','switch','upgraded','damage','recover-damage','audit','returned')
    home=re.search(r'^home_verified=([0-9a-f]{64})$',read(out,'install'),re.M)[1]
    check((d/(run+'.txt')).read_text().splitlines()==['step='+step+'|status=pass' for step in sequence]+
          ['roundtrip=pass|physical=0|phases=12|home='+home],'incomplete execution')
    for step in sequence:
        s=read(out,step)
        if step in ('prior','after-gap','upgraded','returned'):
            regular(s,step=='upgraded')
        elif step.startswith('recover-'):
            recover_check(s,step[8:],home)
        else:
            ok(s,False)
            for marker in ('disk_guard=pass|qemu=1|scsi=6GiB|logical=4096|partition=33','lab_step='+step,
                           'home_verified='+home,'completed='+step,'fixture_result=0'):exact(s,marker)
            contains(s,'reboot: Power down')
    exact(read(out,'install'),'copy_verified='+rt['old'])
    exact(read(out,'stage'),'copy_verified='+rt['new'])
    for step in ('gap','switch'):
        s=read(out,step)
        exact(s,'transition='+step+'|previous=preserved')
        contains(s,'Renamed "root" to "previous"')
        check(('Renamed "next" to "root"' in s)==(step=='switch'),step)
    n=re.findall(r'^mounted_root=(dm-[1-9]\d*)\|name=sailfish-root\|pv=sda33\|dev=\d+:\d+$',read(out,'upgraded'),re.M)
    check(len(n)==1,'mapped root')
    exact(read(out,'damage'),'injected=bad-module-index|target=lab8')
    exact(read(out,'audit'),'rollback_root='+rt['old'])
    exact(read(out,'audit'),'audit=pass|rejected=isolated|data=preserved')
    return dict(steps=len(sequence),synthetic_home_sha256=home,home_bytes=67108864,home_checks=8,
                same_old_root_sha256=rt['old'],root_bytes=2415919104,staged_sha256=rt['new'],
                upgraded_mapping=n[0],restored_states=['missing-root','bad-index'],systemd_handoffs=4)
def negative(d,run):
    out=d/run
    sample=read(out,'recover-damage')
    home=re.search(r'^home_verified=(\w+)$',sample,re.M)[1]
    items=('host_module=','dhcp_lease=','guest_query=pass','rescue_pty=pass','host_carrier=ready','reason=root-abi-digest',
           'protected=/dev/mapper/sailfish-home','protected=/dev/mapper/sailfish-previous','rollback_preflight=',
           'authenticated_rollback=pass','home_verified=','validated_previous=','Renamed "root" to "rejected"',
           'Renamed "previous" to "root"','rollback_committed=','rescue_lab_rc=0')
    for token in items:
        try:recover_check(sample.replace(token,'missing-marker',1),'damage',home)
        except ValueError:continue
        raise ValueError('undetected missing '+token)
    return len(items)
def report(d,run):
    previous=read(d,'before-protect')
    v['scenario'](previous,'badabi')
    protection(previous,'0')
    exact(read(d,'test1/upgraded'),'guest_assert_rc=1')
    check('handoff=pass' not in read(d,'test1/upgraded'),'control reached assertions')
    check(digest(d/'lab8-mapped.ext4')==rt['new'],'test root hash')
    return dict(controls=forced(d),candidate=suite(d),transaction=roundtrip(d,run),negative_checks=negative(d,run),
                run=run,previous_exposed=['home','previous'],physical_boot=False,production_rollback_accepted=False,
                physical_usb=False,original_handset_changed=False,actual_power_cut=False,release_accepted=False)
def repeat(d,other):
    first=json.loads((d/'verified.json').read_text())
    second=dict(candidate=suite(other),transaction=roundtrip(other,'test'),negative_checks=negative(other,'test'))
    check(second==json.loads((other/'proof.json').read_text()),'replay')
    check(second['candidate']==first['candidate'],'boot identity')
    check(second['negative_checks']==first['negative_checks']==16,'negative checks')
    original=dict(first['transaction']);later=dict(second['transaction'])
    check(original.pop('synthetic_home_sha256')!=later.pop('synthetic_home_sha256'),'independent fixtures')
    check(original==later,'different transaction')
    check(digest(other/'lab8-mapped.ext4')==rt['new'],'second fixture')
    raw=read(other,'check-absent')
    for invalid in ['udcs=bad','udcs=dummy_udc.01','udcs=dummy_udc.0 other','udcs=dummy_udc.0\nudcs=dummy_udc.0']:
        try:v['scenario'](raw.replace('udcs=dummy_udc.0',invalid),'absent')
        except ValueError:continue
        raise ValueError('accepted controller marker '+invalid)
    return dict(replays=2,independent_disks=2,normal_boots=4,upgrade_and_rollback_handoffs=8,
                committed_rollback_count=4,changed_user_volumes=0,serial_negative_checks=4,physical=False)
if __name__=='__main__' and sys.argv[2]=='--repeat':
    print(json.dumps(repeat(Path(sys.argv[1]),Path(sys.argv[3])),indent=2,sort_keys=True))
elif __name__=='__main__':
    print(json.dumps(report(Path(sys.argv[1]).resolve(),sys.argv[2]),sort_keys=True,indent=2))
