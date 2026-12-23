#!/usr/bin/env python3
"""Replay native Type-C builds, hardware snapshots and the paired isolated runs.
This verifier never calls a handset, starts a VM or regenerates a package.
"""
from pathlib import Path
import hashlib,struct,subprocess,runpy,json,re,sys
from combine import bundle,script
here=Path(__file__).resolve().parent
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
STOCK='43eb863f10a2b09431bfe4095326d9c0176d296b2dcf2fea82598d8f1d75380c'
OLD='d8ea19c0b3d5c53592ccd1b16b1f8c8a6436700bbf614461428eb2c4e2cf5d1b'
ELF='ee4aed74d080dc5cfc0367de12bea10e035d95263f0f26ca658802eeff577432'
RPM='3e81c2ff38bfcf62560913afd438b94688e278511ba44db30087b8ebcf439da5'
NEVRA='adaptation-marble-usb-modes-0.86.0+mer71-2.aarch64'
SOURCE='ucsi-source-psy-pmic_glink.ucsi.01'
LABELS='stock live peripheral cdp dedicated unknown offline source missing no_partner supply_off dcp sdp pd pps alien settle_device settle_power settle_no_power settle_pd settle_host settle_no_change restored'.split()
def check(ok,why):
    if not ok:raise ValueError(str(why))
def exact(s,*keys):
    rows=s.splitlines()
    for k in keys:check(rows.count(k)==1,'line '+k)
def sha(path):
    with path.open('rb') as s:return hashlib.file_digest(s,'sha256').hexdigest()
def elf(path):
    data=path.read_bytes()
    check(data[:6]==b'\x7fELF\x02\x01','ELF')
    h=struct.unpack_from('<16sHHIQQQIHHHHHH',data)
    check(h[1:3]==(3,183),'AArch64 PIE')
    tags=set()
    for i in range(h[10]):
        typ,flags,off,_,_,size,__,___=struct.unpack_from('<IIQQQQQQ',data,h[5]+i*h[9])
        if typ==2:tags.update(struct.unpack_from('<QQ',data,x)[0] for x in range(off,off+size,16))
    check(0x6ffffef5 in tags and not tags&{15,29},'ELF dynamic table')
    return 'sysv+gnu' if 4 in tags else 'gnu'
def verify_build(d):
    mt=d.parent/'mtp-20261219'
    tools=json.loads((d/'tool-inputs.json').read_text())
    check(len(tools)==22 and sha(d/'tool-inputs.json')=='58c3cb78fac30c989677c469ef7d3c173f141665042777feca19e550adc854bb','signed release tool input map')
    check(sha(here/'type-c.patch')=='43f04cf7dcf063c7aac4ff3e6166ba20ea72d07920499475189ccbce36322e26','patch')
    check(sha(mt/'usb_moded')==OLD and elf(mt/'usb_moded')=='gnu','RPM 1')
    check(sha(mt/'upstream/src/usb_moded-udev.c')=='8a2b7990c5eeec07ccf1ede54fd7467039f30fd976b8d0a19cab1d60bd33db87','upstream')
    for folder in ('trial2','trial3'):
        root=d/folder
        check(sha(root/'usb_moded')==ELF and elf(root/'usb_moded')=='sysv+gnu','RPM 2 executable')
        check(sha(root/'usb_modes.rpm')==RPM,'RPM 2')
        check(sha(root/'inputs.sha256')=='820353e07a118c90c2513c36371436f66e05fe14a71ba012e9e3e3b98ba3941d','input manifest')
        listed={r[66:]:r[:64] for r in (root/'inputs.sha256').read_text().splitlines()}
        check({k[6:]:v for k,v in listed.items() if k.startswith('tools/')}=={t['file']:t['sha256'] for t in tools.values()},'package set')
        for name,h in listed.items():
            if not name.startswith('tools/'):check(sha(root/name)==h,name)
        for file in ['inside.sh','compile.sh','invoke.sh']:check(sha(root/file)==sha(here/file),file)
        log=(root/'build.log').read_text()
        exact(log,'boot='+BOOT,'end='+BOOT,'production_pid=994','final_pid=994','cpu=0','inputs.sha256: OK',
              'input_archive=verified','scope=tmpfs|net=lo|caps=0|sysfs=0|system_bus=0|memory_kib_per_process=262144',
              'aarch64-meego-linux-gnu','13.5.0','warnings=8','compiled=1|arch=arm64|units=24|needed=matched',
              'usb_modes.rpm: digests OK','rpm='+NEVRA,'private_build_cleaned=yes|rc=0','exit=0',
              ELF+'  usb_moded',RPM+'  usb_modes.rpm')
        check(log.count('warning:')==8 and 'error:' not in log,'compiler warnings')
        files=[r for r in log.splitlines() if r.startswith('/usr/')]
        check(files==(mt/'files').read_text().splitlines(),'file list')
        deps=log.split(files[-1]+'\n',1)[1].split('returned=',1)[0].splitlines()
        check(sorted(deps+['rtld(GNU_HASH)'])==sorted((mt/'requires').read_text().splitlines()),'requires')
    for f,out in [('usr/libexec/marble-usb/usb_moded',d/'trial2/usb_moded'),('usr/lib/systemd/system/usb-moded.service.d/95-marble-profiles.conf',here.parent/'95-marble-profiles.conf')]:
        b=subprocess.check_output(['bsdtar','-xOf',d/'trial3/usb_modes.rpm','./'+f],timeout=5)
        check(b==out.read_bytes(),f)
    check(bundle(d)==(d/'paired-rpms.tar').read_bytes(),'paired rpm')
    check(script(bundle(d))==(d/'rpm2.sh').read_text(),'executed instructions')

def verify_power(s):
    exact(s,'boot='+BOOT,'end='+BOOT,'kernel=7.2.8','usb-moded-0.86.0+mer71-1.18.1.jolla.aarch64',
          STOCK+'  /proc/994/exe',STOCK+'  /usr/sbin/usb_moded','MainPID=994','NRestarts=0',
          'path = /sys/class/power_supply/'+SOURCE,'charger_tracking = 1','android_tracking = 0',
          'extcon_tracking = 0','ssh=active','failed=0')
    rounds=re.split(r'^round=\d+$',s,flags=re.M)[1:]
    check(len(rounds)==2,'observations')
    for part in rounds:
        ucsi,bc=part.split('power_supply=qcom-battmgr-usb|',1)
        exact(ucsi,'POWER_SUPPLY_NAME='+SOURCE,'POWER_SUPPLY_ONLINE=1','POWER_SUPPLY_USB_TYPE=[C] PD PD_PPS',
              'udev=POWER_SUPPLY_USB_TYPE=[C] PD PD_PPS','udev=POWER_SUPPLY_ONLINE=1')
        exact(bc,'POWER_SUPPLY_ONLINE=1','udev=POWER_SUPPLY_ONLINE=1','value=/sys/class/typec/port0/data_role|[host] device',
              'value=/sys/class/typec/port0/power_role|source [sink]','value=/sys/class/udc/a600000.usb/state|default',
              'value=/sys/kernel/config/usb_gadget/g1/UDC|a600000.usb','partner=yes','mode_request=s "undefined"',
              'get_target_state=s "undefined"','get_display_status=s "off"','get_charger_state=s "on"','mode_pid=994')
        check(re.search(r'^udev=POWER_SUPPLY_USB_TYPE=[^[]*\[SDP\]',bc,re.M),'BC input')
        check('POWER_SUPPLY_PRESENT=' not in part,'online property overridden')

def paired(text,strict):
    check('Forcing USB state' not in text and 'failed to activate charging' not in text and
          'unexpected=' not in text and 'error:' not in text,'unsupported fallback')
    for line in ['boot='+BOOT,'pid=994','usb_pids=994','ssh=active','udc=a600000.usb','data=default','mode=s "undefined"',
                 'links=02923d61c2b3fc544816c0fcb0d8b405e60bb7b1ccf1f946d94e54a011883d06','failures=0','display=s "off"']:
        check(text.splitlines().count(line)==2,'live state '+line)
    exact(text,'private=tmpfs|pid=1|net=lo|sysfs=0|configfs=0|nodes=4','dbus_interface=identical|dbus_policy=identical',
          'observations=complete|fallback=0|mode_changes_requested=0','isolated_cleanup=complete|same_production=1|result=0',
          'package_scope=matched|files=6|versions=1,2|scriptlets=0|triggers=0','v1.rpm: OK','v2.rpm: OK',
          'v1.rpm: digests OK','v2.rpm: digests OK','incoming: OK','[host] device','source [sink]','POWER_SUPPLY_NAME='+SOURCE,
          'downgrade=identical|scripts=0|unit_not_activated=1','production_rpm_inventory=same|production_dropin=absent')
    if strict:exact(text,'dependency_delta=rtld(GNU_HASH)|old=gnu|new=sysv+gnu')
    check(re.findall(r'^verified_revision=(\d+)\|files=4\|headers=796\|program=(\w+)$',text,re.M)==
          [('2',ELF),('1',OLD),('2',ELF),('1',OLD)],'package transitions')
    check(text.splitlines().count('uninstalled=verified|headers=795|files_remaining=0')==2,'uninstalls')
    check(re.fullmatch(r'phone_probe_exit=0\|log=usbc-rpm[12]-[0-9-]+.log',text.splitlines()[-1]),'terminal status')
    cases=re.findall(r'^sample=(\w+)\n(.*?)^stopped=\1$',text,re.M|re.S)
    check([x for x,body in cases]==LABELS and len(re.findall('^input=',text,re.M))==23,'case names')
    check(text.count('reply=')==46 and text.count('stopped=')==23,'callback count')
    records={}
    for name,body in cases:
        stock=name in ('stock','restored')
        pc=name in ('peripheral','cdp','sdp','pd','pps','settle_device','settle_pd')
        detached=name in ('stock','restored','supply_off','source','settle_power','settle_no_power','alien')
        want='charging_only' if pc else 'undefined' if detached else 'dedicated_charger'
        answer='charging_only_fallback' if pc else want
        modes='developer_mode, '*(2 if stock else 1)+'mtp_mode, charging_only'
        exact(body,'list=s "'+modes+'"','reply=mode_request|s "'+want+'"','reply=get_target_state|s "'+answer+'"')
        check(('unhandled power supply type: C' in body)==(stock or name=='alien'),name+' unexpected C branch')
        check(('usb_moded:' if stock else 'candidate:') in body and 'CONFIGFS detected' in body,name)
        check('syspath=/sys/devices/platform/'+('other' if name=='alien' else 'pmic-glink/pmic_glink.ucsi.0/power_supply/'+SOURCE) in body,'supply source')
        cable='pc_connected' if pc else 'disconnected' if detached else 'charger_connected'
        transitions=re.findall('control_cable_state: (\\w+) -> (\\w+)',body)
        settle=name.startswith('settle_')
        initial='pc_connected' if name=='settle_host' else 'charger_connected' if settle else cable
        expected=[('unknown',initial)]+([(initial,cable)] if initial!=cable else [])
        check(transitions==expected,(name,transitions))
        times=re.findall(r'^\w+:\s+([0-9.]+) D: evaluate online=(\S+) type=(\S+)',body,re.M)
        check(len(times)==(2 if settle else 1),'reevaluation '+name)
        if settle:
            exact(body,'samples=2','earlier=s "'+('charging_only' if name=='settle_host' else 'dedicated_charger')+'"')
            check(.90<float(times[1][0])-float(times[0][0])<1.45,name+' timer')
            if strict:
                exact(body,'settled_usb_type='+('C [PD] PD_PPS' if name=='settle_pd' else '[C] PD PD_PPS'))
        if pc:check('mode_to_use: ask -> charging_only_fallback' in body,name+' policy')
        if name=='live':check('marble type C: power=sink data=host bc=SDP online=1 decision=USB_DCP' in body,name)
        if name in ('stock','live','restored'):exact(body,'POWER_SUPPLY_ONLINE=1','POWER_SUPPLY_USB_TYPE=[C] PD PD_PPS')
        if name in ('peripheral','cdp','settle_pd','settle_device'):check('power=sink data=device bc=' in body,'role')
        records[name]=dict(connection=cable,mode=want,target=answer,evaluations=len(times))
    return records

def integration(d):
    code=runpy.run_path(str(here/'build-trial.py'))
    check(code['compose']()==(d/'run.sh').read_text(),'transaction script')
    check((d/'archive.sha256').read_text().strip()==code['bundle']+'  mobile.tar','bundle receipt')
    check(sha(d/'mobile.sha256')=='8703328afd9a360a83b861111dfa3f5956857e8141ea2557b4c9b0c7ef0ce140','fixture')
    check(sha(d/'board.sha256')=='390b2d7740aa4e2bf7c82ce165f2eec53118eb4fe6537402a9baa0ebc493551b','board set')
    entries={s[66:]:s[:64] for s in (d/'mobile.sha256').read_text().splitlines()}
    check(len(entries)==112 and sum(k.endswith('.rpm') for k in entries)==95,'archive inputs')
    check(entries['board/'+NEVRA+'.rpm']==RPM,'RPM version')
    log=(d/'run1.log').read_text()
    exact(log,'target_abi=7.2.8-marble-hadk2','input=verified|packages=95|device_headers=795|board_headers=40|static_deltas=10|absent_links=8',
          'baseline=verified|static_files=1135|overlay=10|radio=template','negative=missing-kernel-rejected',
          'negative=early-kernel-removal-rejected','rollback=verified|headers=795|static_state=24456cd676b7eaab0baa554d38061ee82304d838a6077f0e7c31fab2c492017b|old_abi=restored',
          'template=verified','clean_hybris=upgrade-and-downgrade-verified|packages=6','after_clean_erase=754','clean_static=46',
          'clean_board=verified|base_headers=754|rpm_install_verify_erase=43|scriptlets=not_executed|os_image=not_tested',
          'mobile_pair=verified|headers=797|common=796|substitution=droid-config-halium-marble|candidate_only=48|hybris=6',
          'cleanup=0','transfer_cleaned=yes|rc=0','phone_exit=0')
    for stage in ('upgrade','clean'):
        exact(log,'hybris='+stage+'|packages=6|verify=pass|new_graphics=1',
              'board='+stage+'|rpm_verify=42|kernel_modules=1393|loose=103|legacy_links=0|appledouble=0|scripts=disabled|dependencies=checked')
    for path in ('usr/libexec/marble-usb/usb_moded','usr/lib64/dsme/marble-iphb.so'):check(log.count(path+': OK')==2,'payload')
    match=re.search(r'^run=(marble-board\.\w+)\|boot='+BOOT+r'\|kernel=7.2.8$',log,re.M)
    check(match and 'sailfish_test=ready|run='+match[1]+'|scope=tmpfs-board-rpm|production_modified=0|boot_changed=0' in log,'board run')
    check(log.count('warning:')==log.count('remove failed: No such file or directory')==8,'legacy warnings')
    return dict(upgrade=48,board=41,kernel=1,graphics=6,headers=797,common=796,rolled_back=795,
                clean_baseline=754,modules=1393,legacy_missing_links=8,all_scripts_executed=False,system_install=False)


def verify(d):
    verify_build(d)
    s=(d/'supply-20261219-054202.log').read_text()
    verify_power(s)
    raw=(d/'psy-raw1-20261219-054408.log').read_text()
    check(sha(d/'psy-raw1-20261219-054408.log')=='d1274703afcb89dd4550f23dcddb5665537fd46330489afc508693e8d1b8e028','raw control')
    check(re.findall('^reply=mode_request[|]s "(.+)"$',raw,re.M)==['undefined','dedicated_charger','charging_only','undefined'],'control modes')
    check(raw.count('unhandled power supply type: C')==1 and 'control_cable_state: unknown -> disconnected' in raw,'raw Type-C')
    early=(d/'usbc-pair2-20261219-055215.log').read_text()
    check(early.count('stopped=')==23 and 'display=s "on"' in early and 'before after differ:' in early and 'phone_probe_exit=1|' in early,'rejected display change')
    check('get_display_status=s "off"' in (d/'supply-clean-20261219-055317.log').read_text(),'later off')
    records=[];instances=[]
    for index,file in enumerate(['usbc-rpm1-20261219-055412.log','usbc-rpm2-20261219-055502.log']):
        text=(d/file).read_text()
        records.append(paired(text,index==1))
        instances.append(re.search(r'^/run/marble-wave11e-probe[.](\w+)/probe: OK$',text,re.M)[1])
    check(len(set(instances))==2 and records[0]==records[1],'repeatability')
    post=(d/'supply-final-20261219-055928.log').read_text()
    exact(post,'test_payload=absent|boot='+BOOT,'end='+BOOT,'get_display_status=s "off"','get_charger_state=s "on"',
          'mode_request=s "undefined"','get_target_state=s "undefined"','baseline_pid=994','usb_pid=994','restarts=0',
          'ssh=active','failed=0','tmp_dirs=0','tmp_roots=0','online=1','udc=a600000.usb','mounted_ffs=0','db=795',
          STOCK+'  /proc/994/exe','audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    check(post.count('.ko: OK')==6,'audio identity')
    test_entries=['reply=mode_request|s "dedicated_charger"','reply=get_target_state|s "charging_only_fallback"',
        'control_cable_state: charger_connected -> pc_connected','decision=USB_DCP','unhandled power supply type: C',
        'display=s "off"','samples=2','settled_usb_type=C [PD] PD_PPS','input=stock','downgrade=identical',
        'headers=795','dbus_policy=identical','v2.rpm: digests OK','isolated_cleanup=complete','phone_probe_exit=0']
    for token in test_entries:
        check(token in text,token)
        try:paired(text.replace(token,'removed',1),True)
        except ValueError:continue
        raise ValueError('false positive '+token)
    return dict(boot=BOOT,kernel='7.2.8',device='marble',sfos='5.3.0.26',
        power_type='C',bc_type='SDP',data_role='host',power_role='sink',udc='default',
        program=ELF,rpm=RPM,nevra=NEVRA,profile='private-only',production_mode='undefined',live_dependencies_changed=False,
        build_count=2,compiler='gcc 13.5.0',warning_count=8,controller_event_delivered_to_original=False,
        observation='real sysfs captured twice, inputs replayed using private files',control_cases=4,
        private_transaction_runs=2,rejected_run='display state changed',rpm_reversion_headers=795,
        test_cases=len(records[0]),delayed_rechecks=6,negative_checks=len(test_entries),
        outcomes=records[0],mobile_integration=integration(d/'integration'),phone_service_restarts=0,temporary_roots_remaining=0,
        audio=11,audio_hashes=6,physical_replug=False,activated=False,physical_transfer=False,hardware_accepted=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
