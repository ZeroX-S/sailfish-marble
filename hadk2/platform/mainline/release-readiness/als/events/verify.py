#!/usr/bin/env python3
"""Offline checks for private SensorFW event delivery on the observed boot."""
import re,json,sys,subprocess,runpy,hashlib,tarfile,io,tempfile
from pathlib import Path
from headers import digest,check
from prepare import PIN,here,assemble
from series import fixture
from integration import OLD,NEW,PREVIOUS,EXPECTED,change
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
ORIGINAL='2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c'
PATCHED='7bb3f8784aab49fcd04beaa392dee253ab97d1c0d5cfa2074e6cef13bcb0b89f'
QT='a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820'
RPM={'current.rpm':'6aa13852bdde1ec426edbf3463bd38be7475bd2d2f58e486cd6f8ccf018d25cf','hadk2.rpm':EXPECTED}
def exact(s,*fields):
    for f in fields:check(s.splitlines().count(f)==1,'line '+f)
def one(s,regex):
    found=re.findall(regex,s,re.M)
    check(len(found)==1,regex)
    return found[0]
def check_build(d):
    first=d/'build7';second=d/'build8'
    for root in [first,second]:
        check(digest(root/'inputs.sha256')=='26254bd6ba3fb2fec69d32558f1104b25d21574be8377f94141662fa53e05f22','inputs')
        log=(root/'build.log').read_text()
        exact(log,'boot='+BOOT,'end='+BOOT,'input_archive=verified','13.5.0','compiler_warnings=8','production_pid=7872',
              'scope=tmpfs|cpu=0|net=lo|caps=0|sysfs=0|system_bus=0|vmem_kib=262144','final_pid=7872','inputs.sha256: OK',
              'native_als=compiled|client_needed=original-plus-stack-guard-loader',
              'package=adaptation-marble-sensorfw-als-0.15.3-2.aarch64|fd09b69334e659afb54479d51dbb8111e9adeedd',
              'package=adaptation-marble-sensorfw-als-0.15.3-2.hadk2.5.aarch64|82455ddff7c1f2afc98af7e48ee790a7fb79aa4a',
              'private_build_cleaned=yes|rc=0','exit=0')
        check(log.count('(BIND_NOW)')==5 and log.count('AArch64')==5 and 'error:' not in log,'executables')
        for file,h in (PIN|RPM).items():
            check(digest(root/file)==h and (first/file).read_bytes()==(second/file).read_bytes(),file)
            exact(log,h+'  '+file)
        for name in ['sensor.c','read.cpp','marblelight.cpp','marblelight.h','light.spec','compile.sh']:
            check(digest(here/name)==digest(root/name),name)
        for pkg in RPM:
            for file,k in [('libalssensor-qt5.so','libalssensor-qt5.so'),('libqtsensors_sensorfw.so','qt5/plugins/sensors/libqtsensors_sensorfw.so')]:
                b=subprocess.check_output(['bsdtar','-xOf',root/pkg,'./usr/lib64/marble-als/'+k],timeout=3)
                check(b==(root/file).read_bytes(),file)
            paths=subprocess.check_output(['bsdtar','-tf',root/pkg],text=True,timeout=3).splitlines()
            check(len(paths)==7 and all(p.startswith('./usr/lib64/marble-als') or p=='./usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf' for p in paths),'package path')
    with tempfile.TemporaryDirectory() as tmp:
        src=Path(tmp)
        runpy.run_path(str(here/'qt-source.py'))['patched'](d,src/'qt')
        runpy.run_path(str(here/'channel.py'))['materialize'](d,src/'sensorfw')
        for f in src.rglob('*'):
            if f.is_file():check(digest(f)==digest(first/f.relative_to(src)),f.name)
    check('out of memory allocating' in (d/'build3/build.log').read_text(),'memory limit control')
    check('libs /run/needed differ' in (d/'build4/build.log').read_text(),'Qt loader control')
    check('phone_probe_exit=1|' in (d/'light-probe2-20261219-063006.log').read_text(),'permission control')

def boundaries(s,synthetic):
    for token in ('boot='+BOOT,'sensorfwd=7872','mce=335','dsme-server=328','pulseaudio=14539','lipstick=14607','usb_moded=994',
                  'screen=4','failures=0','socket=/run/sensord.sock|inode=4750','socket=/run/dbus/system_bus_socket|inode=71',
                  'service=marble-halium-sensor-hal|MainPID=2806|NRestarts=0|ActiveState=active|',
                  'service=marble-halium-sensor-registry|MainPID=1735|NRestarts=0|ActiveState=active|'):
        check(s.splitlines().count(token)==2,token)
    exact(s,'wrong_abi=refused|driver_dependency=checked',
          'adaptation-marble-sensorfw-als-0.15.3-2.aarch64|fd09b69334e659afb54479d51dbb8111e9adeedd',
          'adaptation-marble-sensorfw-als-0.15.3-2.hadk2.5.aarch64|82455ddff7c1f2afc98af7e48ee790a7fb79aa4a',
          'sensor_rpm=installed|scope=private|headers=795|unchanged=794|pre=executed|triggers=0',
          'sensor_rpm=restored|scope=private|headers=795|pre=executed|files=identical|live_unchanged=1',
          'libalssensor-qt5.so: OK','libqtsensors_sensorfw.so: OK','cleanup=0',
          'private_view=complete|system_bus_used=0|fixture_input='+str(int(synthetic)))
    check(re.fullmatch(r'phone_probe_exit=0\|log=[\w.-]+',s.splitlines()[-1]),'completion')
    check('kernel-uname-r(7.2.8-marble-hadk2) is needed by' in s and 'adaptation-marble-halium-sensors = 0.1-56.hadk2.2 is needed by' in s,'wrong build accepted')
    return one(s,r'^run=(marble-als-live[.]\w+)$')
def qt_events(part,label):
    pattern=r'^qt_'+label+r'=(\d+)\|t=(\d+)\|level=(\d+)$'
    entries=re.findall(pattern,part,re.M)
    check([int(i) for i,_,__ in entries]==list(range(1,len(entries)+1)),label)
    return [(int(t),int(v)) for _,t,v in entries]
def snapshots(part):
    return [(int(t),int(v)) for t,v in re.findall(r'^bus=\d+\|\(\(uint64 (\d+), uint32 (\d+)\),\)$',part,re.M)]
def real(s):
    tag=boundaries(s,False)
    outcomes=[]
    cases=re.findall(r'^case=(\w+)\n(.*?)^endcase=\1$',s,re.M|re.S)
    check([k for k,_ in cases]==['missing','stock','patched','absent','prior','both'],'samples')
    stamps=[]
    for key,body in cases:
        channel=ORIGINAL if key=='stock' else PIN['libalssensor-qt5.so'] if key in ('both','absent') else PATCHED
        client=PIN['libqtsensors_sensorfw.so'] if key in ('both','prior','absent') else QT
        exact(body,'isolation='+key+'|host_bus=absent|net=lo|sysfs=0|hal=0|input=0','qt_plugin='+client,
              'private_sensor_service=finished|mode='+key)
        check(one(body,r'^daemon=\d+\|channel=(\w+)$')==channel,'channel')
        rounds=re.findall(r'^observe='+key+r'\|round=(\d+)\n(.*?)^finished='+key+r'\|round=\1$',body,re.M|re.S)
        check(len(rounds)==(2 if key in ('prior','both') else 1),'sessions')
        workers=re.findall(r'^als_open=tcs3701\|pid=(\d+)\|uid=100000$',body,re.M)
        events=[int(t) for t in re.findall(r'^als_event=1\|monotonic_us=(\d+)\|lux=0$',body,re.M)]
        available=key not in ('missing','absent')
        check(len(events)==len(workers)==len(set(workers))==(len(rounds) if available else 0),'worker count')
        check(body.count('als_event=')==body.count('als_closed=')==len(events),'light source events')
        for worker in workers:exact(body,'als_closed=1|samples=1|pid='+worker,'Child '+worker+' died with code 0')
        for idx,(num,part) in enumerate(rounds):
            check(int(num)==idx+1,'order')
            exact(part,'private_client_uid=100000|ssc_plugin=1|channel=1|binder_plugin=0')
            start=int(one(part,r'^qt_begin=(\d+)\|uid=100000\|sensors=2$'))
            end,light,ambient,ignored=map(int,one(part,r'^qt_end=(\d+)\|light=(\d+)\|ambient=(\d+)\|ignored=(\d+)\|active=0,0$'))
            t=events[idx] if available else 0
            if available:
                check(start<t<end and (not stamps or stamps[-1]<t),'fresh reading')
                stamps.append(t)
            expect=t if key in ('patched','both','prior') else 0
            check(snapshots(part)==[(expect,0)]*3,'timestamp/value pair')
            check(qt_events(part,'lux')==([(t,0)] if expect else []),'Qt lux')
            check(qt_events(part,'ambient')==([(t,1)] if key in ('prior','both') else []),'Qt level')
            stale=int(key in ('missing','patched','stock') or (key=='prior' and idx==1))
            check((light,ambient,ignored)==(int(bool(expect)),int(key in ('both','prior')),stale),'cache')
            release=t if key in ('patched','prior') else 0
            exact(part,f'after_release={key}|((uint64 {release}, uint32 0),)')
            if key=='both':outcomes.append(dict(stamp_us=t,delay_us=t-start,lux=0,ambient=1,stale=0,after_release=release))
    check(len(stamps)==6,'acquisitions')
    return dict(run=tag,worker_events=len(stamps),paired=outcomes)


def series(s):
    run=boundaries(s,True)
    check('als_event=' not in s and 'als_open=' not in s and 'source-test.sh' in s,'synthetic case')
    sent=[(int(t),int(v))for v,t in re.findall(r'^fixture_sent=(\d+)\|t=(\d+)$',s,re.M)]
    sequence=[0,9,10,79,80,399,400,2499,2500,0]
    check([v for t,v in sent]==sequence*2 and [t for t,v in sent]==sorted({t for t,v in sent}),'timed input')
    for k in ['fixture_invalid=6','fixture_repeat_invalid=20','fixture_peer=closed']:
        check(s.splitlines().count(k)==2,k)
    parts=re.findall(r'^observe=both\|round=(\d+)\n(.*?)^finished=both\|round=\1$',s,re.M|re.S)
    check(len(parts)==2,'fixture sessions')
    for num,part in parts:
        start=(int(num)-1)*10;this=sent[start:start+10]
        check(qt_events(part,'lux')==this,'filtered data')
        levels=list(zip([this[i][0] for i in [0,2,4,6,8,9]],[1,2,3,4,5,1]))
        check(qt_events(part,'ambient')==levels,'Qt levels')
        poll=snapshots(part)
        check(len(poll)==9 and set(poll)<=set(this) and len(set(poll))>=7,'D-Bus samples')
        check(one(part,r'^qt_end=(\d+)\|light=10\|ambient=6\|ignored=0\|active=0,0$'),'fixture counters')
        exact(part,'after_release=both|((uint64 0, uint32 0),)')
    return dict(run=run,values=20,level_changes=12,invalid_rejected=52,real_input=False)

def joint(d):
    tool=runpy.run_path(str(here/'build-trial.py'));p=d/'integration'
    check((p/'run.sh').read_text()==tool['compose'](),'joint recipe')
    exact((p/'archive.sha256').read_text(),tool['bundle']+'  mobile.tar')
    check(digest(p/'mobile.sha256')=='6c5824673331d2732740839ec23606d5e6cac357f2237f477e5ad525b1a52d12','input manifest')
    ref=d.parent/'usb-supply-20261219/integration'
    def records(path):return {l[66:]:l[:64] for l in path.read_text().splitlines()}
    for name in ['board.sha256','mobile.sha256']:
        before=records(ref/name);after=records(p/name)
        change(before)
        if name.startswith('mobile'):
            check(before['board-versions']!=after['board-versions'],'name list')
            before.pop('board-versions');after.pop('board-versions')
            check(sum(k.endswith('.rpm') for k in after)==95,'package count')
        check(before==after,'unrelated package changed')
    s=(p/'run1.log').read_text()
    exact(s,'target_abi=7.2.8-marble-hadk2','input=verified|packages=95|device_headers=795|board_headers=40|static_deltas=10|absent_links=8',
          'baseline=verified|static_files=1135|overlay=10|radio=template','negative=missing-kernel-rejected','negative=early-kernel-removal-rejected',
          'rollback=verified|headers=795|static_state=24456cd676b7eaab0baa554d38061ee82304d838a6077f0e7c31fab2c492017b|old_abi=restored',
          'template=verified','clean_hybris=upgrade-and-downgrade-verified|packages=6','after_clean_erase=754','clean_static=46',
          'clean_board=verified|base_headers=754|rpm_install_verify_erase=43|scriptlets=not_executed|os_image=not_tested',
          'mobile_pair=verified|headers=797|common=796|substitution=droid-config-halium-marble|candidate_only=48|hybris=6',
          'cleanup=0','transfer_cleaned=yes|rc=0','phone_exit=0')
    tag=one(s,r'^run=(marble-board[.]\w+)\|boot='+BOOT+r'\|kernel=7.2.8$')
    exact(s,'sailfish_test=ready|run='+tag+'|scope=tmpfs-board-rpm|production_modified=0|boot_changed=0')
    check(s.count('warning:')==s.count('remove failed: No such file or directory')==8,'legacy links')
    for branch in ('upgrade','clean'):
        exact(s,'hybris='+branch+'|packages=6|verify=pass|new_graphics=1',
              'board='+branch+'|rpm_verify=42|kernel_modules=1393|loose=103|legacy_links=0|appledouble=0|scripts=disabled|dependencies=checked')
    for f in ['usr/lib64/marble-als/libalssensor-qt5.so','usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so',
              'usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf','usr/libexec/marble-usb/usb_moded','usr/lib64/dsme/marble-iphb.so']:
        check(s.splitlines().count(f+': OK')==2,f)
    return dict(revision=5,upgrades=48,board=41,kernel=1,hybris=6,restored=[795,754],pre_scripts_in_joint_test=False,
                kernel_modules=1393,unrelated_rpm_changes=0,executed_kernel=False)
def verify(d):
    check_build(d)
    archive,script=assemble(d,d/'build8')
    outcomes=[]
    for n,path in [(5,'light-probe5-20261219-063556.log'),(6,'light-probe6-20261219-063719.log')]:
        check((d/f'probe{n}.sh').read_text()==script and (d/f'probe{n}.tar').read_bytes()==archive,'test identity')
        s=(d/path).read_text()
        outcomes.append(real(s))
    check(outcomes[0]['run']!=outcomes[1]['run'],'duplicate run')
    data,program=fixture(d,d/'build8')
    check(data==(d/'bench1.tar').read_bytes() and program==(d/'bench1.sh').read_text(),'fixture inputs')
    simulated=series((d/'als-bench1-20261219-063655.log').read_text())
    bad=['wrong_abi=refused','cleanup=0','screen=4','uid=100000','als_closed=1','als_event=1','\nlibalssensor-qt5.so: OK',
         'after_release=both','sensor_rpm=restored','sensorfwd=7872','als_open=tcs3701','fixture_input=0','ignored=1','private_client_uid=100000',
         'host_bus=absent','qt_lux=1','qt_ambient=1','bus=2|','binder_plugin=0','private_sensor_service=finished|mode=both']
    for token in bad:
        check(token in s,token)
        try:real(s.replace(token,'removed',1))
        except (ValueError,IndexError):continue
        raise ValueError('missed negative test: '+token)
    return dict(boot=BOOT,kernel='7.2.8',light_source='independent SSC TCS3701',sensorfw_binding='private',
        stock_channel=ORIGINAL,live_timestamps_from_android_hal_verified=False,physical_light_change=False,
        automatic_brightness_accepted=False,hadk98_accepted=False,physical_sample_lux=0,primary_samples=4,
        worker_opens_closes=sum(r['worker_events'] for r in outcomes),real_sequences=outcomes,simulated=simulated,packages=RPM,
        joint=joint(d),native_builds=2,rpm_preflight_executed=True,production_install=False,negative_cases=len(bad))
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))

