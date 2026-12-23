#!/usr/bin/env python3
"""Verify the recorded power state and the isolated PID 1 argument dispatch."""
import hashlib,json,os,re,sys,subprocess,tempfile,struct,zlib
from pathlib import Path
from derive import generate,init
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'standalone'))
from receipts import BOOT,lines,exact,need,digest
from layout import read_paths,regular,USR,ETC,packaged_text
BOOTHELP='/usr/lib/startup/get-initial-bootstate'
BLOCK={'sshd.socket','sshd.service','sshd@.service','sshd-keys.service','runlevel-user-done.service'}
def current(d):
    phone=lines(d/'marble-charge-20261219-053529.log','da8f799e770dd5d2c5051116d0e1f9a6cb75887923258a81de907804b6287d1e')
    usb=lines(d/'marble-usb-state-20261219-053552.log','6141ec1a38d6da4cb18270c7cdc57100d9563d1990f82ddbddb86a1a80bba160')
    later=lines(d/'marble-usb-events-20261219-053624.log','8c9c0c6397038bf6891d8da45725bcb4100e76039b7d8abe7f29b06e0fde3fc2')
    for records in (phone,usb,later):need(records[0]=='boot='+BOOT and records[-1]=='end='+BOOT,'same device boot')
    exact(phone,'kernel=7.2.8','default=graphical.target','pid1_actdead=0','kernel_actdead=0',
          'bootconfig=absent','BOOTSTATE=USER','SESSION_TARGET=default.target',
          'get_display_status=s "off"','get_charger_state=s "on"','get_battery_level=i 100',
          'get_battery_status=s "full"','qcom-battmgr-bat/capacity=100','qcom-battmgr-bat/status=Full',
          'qcom-battmgr-usb/online=1','usb_mode=s "undefined"')
    for key,state in [('actdead.target','inactive'),('actdead-pre.target','inactive'),('graphical.target','active'),
                      ('initial-bootstate.service','active'),('usb-moded.service','active'),
                      ('marble-halium-battery.service','active'),('marble-halium-physical-radio@typec.service','active')]:
        row,=[x for x in phone if x.startswith('unit='+key+'|')]
        need('ActiveState='+state+'|' in row,key)
    exact(usb,'MainPID=994','NRestarts=0','Result=success','ActiveState=active','ssh=active',
          'attribute=/sys/class/udc/a600000.usb/state|default','attribute=/sys/kernel/config/usb_gadget/g1/UDC|a600000.usb',
          'attribute=/sys/class/power_supply/qcom-battmgr-usb/online|1','function=mass_storage.usb0',
          'get_modes=s "developer_mode, developer_mode, mtp_mode, charging_only"',
          'process=mtp_service|count=0','process=adbd|count=0','mounted_mtp=0')
    exact(later,'/sys/class/udc/a600000.usb/state=default','/sys/kernel/config/usb_gadget/g1/UDC=a600000.usb',
          '/sys/class/power_supply/qcom-battmgr-usb/online=1','lun=empty','pid=994')
    for log in (usb,later):exact(log,'mode_request=s "undefined"','get_target_state=s "undefined"')
    old=lines(d.parent/'mtp-20261219/phone4.log')
    for field in ('mode_pid=994','config=configured','boot='+BOOT,'s "charging_only"'):
        need(field in old,field)
    identity=[row for row in later if row.endswith('  /usr/sbin/usb_moded')]
    need(len(identity)==1 and identity[0] in old,'USB binary')
    return phone

def loader_args(w):
    src=w/'usb-lab-20261219-rollback/p4/offline-only.boot.bin'
    with src.open('rb') as fd:raw=fd.read(1048576)
    need(hashlib.sha256(raw).hexdigest()=='d0636d65c01951343feb4adf5ca10f4c899e4f8e753f088758413445bf70ec46','boot prefix')
    z=zlib.decompressobj(31)
    data=z.decompress(raw[4096:4096+struct.unpack_from('<I',raw,8)[0]],3000000)
    need(z.eof,'loader size')
    args,=[r[9:].decode() for r in data.split(b'\0') if r.startswith(b'bootargs=')]
    need('rdinit=/init' in args and not any(x in args for x in ('androidboot.mode=','actdead','systemd.unit=')),'boot reason')
    return args

def dependencies(d,phone):
    names,table,_=read_paths(d.parent/'standalone-20261219')
    samples={p:h for h,p in (row.split('  ',1) for row in phone if re.match('^[a-f0-9]{64}  /',row))}
    need(len(samples)==7,'sample')
    for p,h in samples.items():need(regular(table,p)[1]==h,p)
    for name in BLOCK:need(ETC+name not in table,'unit shadow '+name)
    for name in ('sshd.socket','sshd-keys.service','usb-moded.service','initial-bootstate.service','dsme.service'):
        need(table[USR+'actdead-pre.target.wants/'+name][0][2]=='../'+name,name)
    for name in ('start-user-session.service','runlevel-actdead-done.service'):
        need(table[USR+'actdead.target.wants/'+name][0][2]=='../'+name,name)
    animation='/usr/lib/systemd/user/actdead-session.target.wants/jolla-actdead-charging.service'
    need(table[animation][0][2]=='../jolla-actdead-charging.service','charging UI')
    need(table[USR+'default.target'][0][2]=='graphical.target','default target')
    extra=[USR+x for x in ('runlevel-actdead-done.service','runlevel-user-done.service','initial-bootstate.service','dsme.service')]
    extra.append(ETC+'marble-halium-hwc2-session.service')
    src=packaged_text(d,names,table,list(samples)+extra)
    checks={USR+'actdead.target':['Requires=actdead-pre.target'],USR+'actdead-pre.target':['Requires=basic.target'],
        USR+'initial-bootstate.service':['ConditionPathExists=/run/systemd/boot-status','Before=dsme.service'],
        USR+'dsme.service':['EnvironmentFile=-/run/systemd/boot-status/bootstate','Environment=BOOTSTATE=USER'],
        USR+'runlevel-actdead-done.service':['runlevel-change-done ACT_DEAD'],USR+'runlevel-user-done.service':['runlevel-change-done USER'],
        ETC+'start-user-session.service.d/95-marble-hwc2.conf':['runlevel-user-done.service','Requires=marble-halium-hwc2-session.service'],
        ETC+'marble-halium-hwc2-session.service':['Requires=droid-hal-init.service','RequiresMountsFor=/home'],
        ETC+'usb-moded.service.d/90-marble-configfs.conf':['Wants=marble-halium-physical-radio@typec.service marble-halium-battery.service']}
    for key,wanted in checks.items():
        for term in wanted:need(term in src[key],key+' '+term)
    need(hashlib.sha256(src[BOOTHELP].encode()).hexdigest()=='48d51997ecb59febf8e1db8a7a5bb5e3588e390acb2c54068f9a52ae3d59a97b','session script')
    return src[BOOTHELP]


def test_dispatch(raw,loader,helper):
    added=raw.split('# Sourced into the offline derived init only.',1)[1].split('bb touch /run/marble-hardware',1)[0]
    added=added[added.index('marble_boot_target()'):]
    need(added.count('</proc/cmdline')==1 and added.count('marble_charge_setup /run')==1,'test seam')
    test='''set -eu
bb() { case "$1" in mkdir|ln) command "$@" ;; *) exit 11;; esac; }
rescue() { echo "$1"; exit 19; }
'''+added.replace('</proc/cmdline','<cmdline').replace('marble_charge_setup /run','marble_charge_setup run')
    test+='''printf 'argc=%s\\n' "$#"
if [ "$#" -ne 0 ];then printf 'arg=%s\\n' "$@";fi
'''
    need(helper.count('/proc/1/cmdline')==2,'session helper command reads')
    helper=helper.replace('/proc/1/cmdline','pid1')
    cases=[(loader,'user'),('quiet androidboot.mode=normal','user'),('charger=1 usb_online=1','user'),
           ('rdinit=/init systemd.unit=marble-lab.target','user'),('xandroidboot.mode=charger','user'),
           ('quiet -- androidboot.mode=charger','user'),
           ('androidboot.mode=charger','charge'),('systemd.unit=actdead.target','charge'),
           ('androidboot.mode=charger systemd.unit=actdead.target','charge'),
           ('androidboot.mode=normal systemd.unit=actdead.target','reject'),
           ('androidboot.mode=charger systemd.unit=graphical.target','reject'),
           ('androidboot.mode=charger androidboot.mode=normal','reject'),
           ('androidboot.mode=charger androidboot.mode=charger','reject'),
           ('androidboot.mode=','reject'),('androidboot.mode=other','reject'),
           ('systemd.unit=actdead.target systemd.unit=rescue.target','reject')]
    outputs=[]
    for args,want in cases:
        with tempfile.TemporaryDirectory() as loc:
            p=Path(loc);(p/'cmdline').write_text(args+'\n')
            (p/'run').mkdir()
            kwargs=dict(cwd=p,env={'PATH':'/usr/bin:/bin','LC_ALL':'C'},timeout=3,capture_output=True,text=True)
            proc=subprocess.run(['/bin/sh','-s'],input=test,**kwargs)
            if want=='reject':
                need(proc.returncode==19 and proc.stdout=='inconsistent-boot-reason\n' and
                     not list((p/'run').iterdir()),args)
                outputs.append(want);continue
            need(proc.returncode==0 and not proc.stderr,proc.stderr)
            charge=want=='charge'
            expected=['argc=1','arg=--unit=actdead.target'] if charge else ['argc=0']
            need(proc.stdout.splitlines()==expected,args)
            status=p/'run/systemd/boot-status'
            if charge:
                folder=p/'run/systemd/system'
                need(status.is_dir() and {t.name for t in folder.iterdir()}==BLOCK,'unit scope')
                for name in BLOCK:need(os.readlink(folder/name)=='/dev/null',name)
            else:
                need(not list((p/'run').iterdir()),'normal policy changed')
                status.mkdir(parents=True)
            cmd=b'/usr/lib/systemd/systemd\0'
            if charge:cmd+=b'--unit=actdead.target\0'
            (p/'pid1').write_bytes(cmd)
            r=subprocess.run(['/bin/sh','-s','--','run/systemd/boot-status'],input=helper,**kwargs)
            need(r.returncode==0,r.stderr)
            state,session=('ACT_DEAD','actdead-session.target') if charge else ('USER','default.target')
            need((status/state).is_file() and (status/'bootstate').read_text()==f'BOOTSTATE={state}\nSESSION_TARGET={session}\n',args)
            outputs.append(want)
    return {k:outputs.count(k) for k in ('user','charge','reject')}

def verify(d):
    facts=current(d)
    helper=dependencies(d,facts)
    text=generate()
    need(text==(d/'init.preview').read_text() and text.endswith('exec /bin/busybox switch_root /sysroot "$init" "$@"\n'),'preview changed')
    anchor=init.read_text().split('bb touch /run/marble-hardware')[0]
    need(text.startswith(anchor) and text.count('validate_root\n')==2,'integrity checks moved')
    checks=test_dispatch(text,loader_args(d.parent),helper)
    return dict(boot=BOOT,mode='ordinary-user',kernel='7.2.8',usb_power_online=True,capacity=100,mce_agrees=True,
                usb_moded_pid=994,earlier_usb='configured/charging_only',current_usb='default/undefined',udc_bound=True,
                mtp_mounted=False,backing_file=False,origin_of_transition='unknown',
                comparison_files=7,conditional_masks=sorted(BLOCK),test_cases=checks,
                verified_p4_argument_for_charge=False,bootloader_propagation_proven=False,
                actual_charging_boot=False,systemd_execution_tested=False,offline_text_only=True,slot_changed=False,
                phone_services_changed=False,hadk_131_accepted=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))

