#!/usr/bin/env python3
"""Validate the local rescue candidate, physical read-only evidence and lab logs."""
from pathlib import Path
import json,hashlib,sys,runpy,re,gzip
here=Path(__file__).resolve().parent
p=runpy.run_path(str(here/'pack.py'));check=p['check'];sha=p['sha']
boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
reasons={'absent':'userdata-not-found','wrong':'userdata-partname-mismatch','empty':'lvm-activation',
         'nofs':'root-inspection','noinit':'systemd-missing','noexec':'systemd-not-executable',
         'nosfos':'root-identity','wrongrelease':'root-release','noabi':'root-abi','badabi':'root-abi-digest',
         'badinit':'systemd-digest','noloader':'loader-missing'}
def digest(path):
    with path.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
def contains(s,*words):
    for token in words:check(token in s,token)
def exact(s,token):check(s.splitlines().count(token)==1,token)
def scenario(s,case):
    # Shared PL011: a guest printk can land between the stdio marker and LF.
    # Split only this exact module diagnostic, leaving the log untouched.
    s=re.sub(r'^(udcs=dummy_udc\.0)(?=\[\s*\d+\.\d+\] dummy_hcd: loading out-of-tree module taints kernel\.$)',
             r'\1\n',s,flags=re.M)
    reason=reasons[case]
    exact(s,'reason='+reason)
    for row in ('guest_kernel=7.2.8-marble-hadk2','udcs=dummy_udc.0','gadget_state=configured',
        'composite=pass|acm=1|ecm=1','shell_pty=1','dhcp_server=live',
        'dhcp_lease=192.168.231.2|interface=usb1','usb_data=pass|echo_replies=2','guest_query=pass|boot_match=1',
        'rescue_pty=pass','controlled_host=pass','rescue_lab_rc=0'):exact(s,row)
    contains(s,'marble-lvm2: rescue-enter reason='+reason+'\n','marble-usb-witness|state=configured',
        '192.168.231.1 dev usb1','udhcpd: sending ACK to 192.168.231.2','reboot: Power down')
    for bad in ('recovery module failed','Kernel panic','qemu_timeout','handoff=pass','BUG: ','Oops: ',
        'WARNING: CPU:','block protection failed','missing_applet','openpty:','lastlog_openseek:',
        'couldn\'t execute','no lease, failing','ssh-ed25519 ','unknown symbol'):
        check(bad not in s,bad)
    check(s.count('marble-lvm2: rescue-enter reason=')==1,case+' reason count')
    if case in ('absent','wrong'):
        check('Volume group' not in s and 'logical volume(s)' not in s,case+' LVM activation')
    if case=='absent':check('protected=' not in s,'missing partition')
    elif case=='wrong':exact(s,'protected=/dev/sda33|ro=0') # wrong partition was not reconfigured
    else:exact(s,'protected=/dev/sda33|ro=1')
    if case not in ['absent','wrong','empty']:
        exact(s,'protected=/dev/mapper/sailfish-root|ro=1')
        exact(s,'fixture_vg=prepared|mode='+case)
    stamp=float(re.search(r'\[\s*([\d.]+)\] marble-lvm2: rescue-enter',s)[1])
    if case=='absent':check(58<=stamp<85,'storage timeout')
    return dict(reason=reason,enter_guest_s=stamp,usb_enumerated=True,dhcp=True,traffic=True,key_only_session=True,
                interactive_pty=True,protected_devices=re.findall(r'^protected=(.*)$',s,re.M))
pins={
    'p2': ('ef66eb4575e7fb8b119021512605f07596044482ceb26c260915033672d0d377',
           '4feac938ff053cdd13ab0ba04c80d455cc128701d15875c75246b389824e4b5c'),
    'p3': ('53d577a79628a0b1090390ebb336520631fd7e7dc531a9d70f3079da455f9d46',
           '3340489a142608d815d8f217f4f569d38d31d44255468f01da4c89a13211e0ad'),
    'p4': ('bc10b58e86a7365926b76b9b2d183c8d486e694d5674e4cf08de936497a32593',
           '375653947765819056739d28cefb3f35252ce797278bc9b28fd2a184ba7396ee')}
def code(d,rev='p2'):
    bootpin,fitpin=pins[rev]
    image=(d/rev/'offline-only.boot.bin').read_bytes()
    info=json.loads((d/rev/'report.json').read_text())
    for file in ('offline-only.boot.bin','offline-only.fit.bin','report.json'):
        check(digest(d/rev/file)==digest(d/(rev+'b')/file),file)
    fit=(d/rev/'offline-only.fit.bin').read_bytes()
    check(sha(image)==info['boot']==bootpin,'boot hash')
    check(sha(fit)==info['fit']==fitpin,'FIT hash')
    ref=d.parent/'boot-candidate-20261219/candidate'
    prev=(ref/'offline-only.boot.bin').read_bytes()
    old=(ref/'offline-only.fit.bin').read_bytes()
    check(sha(prev)==p['base_transport'] and sha(old)==p['base_fit'],'baseline')
    a,b=[p['fdt'](f) for f in (old,fit)]
    check(a.keys()==b.keys() and {k for k in a if a[k]!=b[k]}=={'/images/ramdisk/data','/images/ramdisk/hash-1/value'},'unexpected FIT differences')
    for key in ('ramdisk','kernel','fdt'):
        path='/images/'+key+'/'
        check(p['sha'](b[path+'data'])==bytes(b[path+'hash-1/value']).hex(),key+' digest')
    changed=p['verify'](gzip.decompress(a['/images/ramdisk/data']),gzip.decompress(b['/images/ramdisk/data']),rev=='p3',rev=='p4')
    check(info['changed']==changed and info['other_records']==160-len(changed) and info['modules_preserved']==19,'initrd')
    loader,board=p['capsule']['decode'](image)
    oldcode,previousboard=p['capsule']['decode'](prev)
    check(loader==oldcode.replace(p['base_fit'].encode(),info['fit'].encode()) and board==previousboard,'loader')
    check(image[:8]==prev[:8] and image[12:4096]==prev[12:4096] and len(image)==len(prev)==34607104,'boot envelope')
    p['capsule']['layout'](loader,fit,image)
    check(not info['device_booted'] and not info['test_module_included'],'scope')
    check(p['sha'](b['/images/ramdisk/data'])==info['initramfs'],'initramfs')
    return info
def proof(d):
    report=code(d)
    host=(d/'device.log').read_text()
    slots=(d/'slots02.log').read_text()
    contains(host,'boot='+boot,'end='+boot,'kernel=7.2.8\n','PARTNAME=userdata','lv=sailfish-root|ro=0\nsda33',
             'lv=sailfish-home|ro=0\nsda33','usb_moded=active','bound=a600000.usb','ssh=active',
             'attribute=/sys/class/udc/a600000.usb/state|configured')
    contains(slots,'boot='+boot,'boot_a=known|prefix=34607104','slot=a','primary_crc32=pass|backup_crc32=pass',
             'slots=verified|write=0|changed_boot=0|b_partitions=3')
    for part in ('boot_b','vendor_boot_b','dtbo_b'):exact(slots,'/dev/disk/by-partlabel/'+part+': OK')
    check(slots.count('|logical=4096')==4,'logical geometry')
    neg=(d/'initial5.log').read_text()
    contains(neg,'shell_pty=0','guest_query=pass|boot_match=1','pty_allocate: openpty: No such file or directory')
    check('rescue_pty=pass' not in neg,'control false positive')
    normal=json.loads((d/'normal2/report.json').read_text())
    check(normal['fit']==report['fit'] and normal['ramdisk']==report['initramfs'] and normal['handoffs']==2 and normal['test_target'],'normal path')
    for idx in (0,1):
        data=(d/f'normal2/normal{idx}.log').read_text()
        contains(data,'guest_kernel=7.2.8-marble-hadk2','handoff=pass|vg=sailfish|lv=root|sda33=userdata|pid1=systemd|sfos=5.3.0.26',
               'integrated_qemu=verified|packages=795|kernel_modules=1393','guest_assert_rc=0',"qemu_memory=('normal',)|fd_count=2")
        check(not any(x in data for x in ('rescue-enter','Kernel panic','dummy_udc','dummy_hcd','WARNING: CPU:')),'unexpected normal path')
    cases={}
    for case in reasons:
        data=(d/f'check-{case}.log').read_text()
        cases[case]=scenario(data,case)
    tests=['shell_pty=1','dhcp_server=live','guest_query=pass|boot_match=1','rescue_pty=pass',
        'protected=/dev/sda33|ro=1','protected=/dev/mapper/sailfish-root|ro=1','rescue_lab_rc=0',
        'composite=pass|acm=1|ecm=1','usb_data=pass|echo_replies=2','reason=loader-missing']
    for item in tests:
        try:scenario(data.replace(item,'missing-marker',1),'noloader')
        except ValueError:continue
        raise ValueError('accepted missing '+item)
    rebind=(d/'cables2.log').read_text()
    for token in ('dhcp_lease=192.168.231.2|interface=usb1','usb_data=pass|echo_replies=2',
                  'guest_query=pass|boot_match=1','rescue_pty=pass','controlled_host=pass'):
        check(rebind.splitlines().count(token)==3,token)
    for n in (1,2):
        exact(rebind,f'replug={n}|acm=1|ecm=1|servers_unchanged=1')
    numbers=re.findall(r'^enumeration=[12]\|devnum=([0-9]+)$',rebind,re.M)
    check(len(numbers)==len(set(numbers))==2,'USB enumeration')
    exact(rebind,'rescue_lab_rc=0')
    if any(token in rebind for token in ('Kernel panic','no lease, failing','error -71','qemu_timeout=')):raise ValueError('reconnect error')
    contains((d/'cables1.log').read_text(),'error -71')
    contains((d/'p2-wrong.log').read_text(),'udhcpc: no lease, failing')
    return dict(candidate=report,ordinary_systemd=normal,failures=cases,rebindings=2,
                dummy_soft_connect_result='error -71',
                scenarios=len(cases),negative_checks=len(tests),physical_usb_test=False,
                existing_phone_boot=boot,slot_writes=False,production_rollback_accepted=False)
if __name__=='__main__':print(json.dumps(proof(Path(sys.argv[1])),sort_keys=True,indent=2))
