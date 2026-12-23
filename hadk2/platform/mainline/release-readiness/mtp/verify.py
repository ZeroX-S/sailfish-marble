#!/usr/bin/env python3
"""Replay the immutable device and builder evidence. No device access."""
import hashlib,json,re,sys
from pathlib import Path
here=Path(__file__).resolve().parent
boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
package='adaptation-marble-usb-modes-0.86.0+mer71-1.aarch64.rpm'
rpm='a066b04efc3f77818d49fa13e9aa26aa1b228b419e16594ae4ef0603a17521ca'
pinned='d8ea19c0b3d5c53592ccd1b16b1f8c8a6436700bbf614461428eb2c4e2cf5d1b'
official='43eb863f10a2b09431bfe4095326d9c0176d296b2dcf2fea82598d8f1d75380c'
rebuilt='db11854e00e199d2484d58567ff91b7e12234ad56275b6c1a1d57b6a2cb77371'
def need(ok,detail):
    if not ok:raise ValueError(detail)
def exact(s,*items):
    for token in items:need(s.splitlines().count(token)==1,token)
def modes(n):return 's "'+('developer_mode, '*n)+'mtp_mode, charging_only"'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def phone(s,pid,trial):
    exact(s,'boot='+boot,'mode_pid='+pid,'ssh=active','config=configured','bound=a600000.usb',
          'mnt=0','failed=0','s "charging_only"',modes(2),official+'  /usr/sbin/usb_moded',
          'production_rpm=test-only','private_rpm=pass|dropin=matched',
          'scope=tmpfs|net=lo|devices=4|sysfs=0|configfs=0|pid=1',
          'isolated_query=pass|stock=2|candidate=1|restored=2|requests=0|policy=matched',
          'temporary_rollback=pass|headers=795|production=unchanged|usb=unchanged',
          f'phone_probe_exit=0|log=mtp19-private{trial}.log')
    seq=re.findall(r'^case=(\w+)\nreply=(s .+)$',s,re.M)
    need(seq==[('stock',modes(2)),('candidate',modes(1)),('restored',modes(2))],'observed mode lists')
    need(s.count('reply=')==3 and s.count('phone_probe_exit=')==1,'ambiguous transaction')
    return re.search(r'^/run/marble-usb-private\.(\w+)/test-root/usr/libexec/marble-usb/usb_moded: OK$',s,re.M)[1]
def report(d):
    def load(name):return (d/(name+'.log')).read_text()
    a=load('before')
    need(a==load('post-state'),'live service or device changed')
    pid=re.search('^MainPID=(\\d+)$',a,re.M)[1]
    exact(a,'boot='+boot,'end='+boot,'kernel=7.2.8','Result=success','ActiveState=active','NRestarts=0',
          'attribute=/sys/class/udc/a600000.usb/state|configured','attribute=/sys/kernel/config/usb_gadget/g1/UDC|a600000.usb',
          'functionfs_available=1','functionfs_mounted=0','adbd_processes=0','mtp_processes=0','ssh=active')
    cfg=load('config')
    need(cfg==load('post-config'),'configuration changed')
    exact(cfg,'boot='+boot,'end='+boot,'query=get_modes|'+modes(2),'query=get_available_modes|'+modes(2),
          'query=mode_request|s "charging_only"','query=get_target_state|s "charging_only"','query=get_config|s "ask"',
          'lun_backing=none','mtp_processes=0','adbd_processes=0','function_mtp = ffs.mtp','function_rndis = ecm.usb0',
          'mtp_mode = users','rpm_delta=usb-moded')
    ref=load('compare')
    exact(ref,'user_home=/dev/mapper/sailfish-home ext4','user_lv=present','network_interface = rndis0',
          'network_interface = usb0','devmode_unit=masked',official+'  /usr/sbin/usb_moded')
    exact(load('post-capability'),'tmp_roots=0')
    audio=load('after-audio')
    need('audio11=preserved|top_legacy=Y|tdm_endpoint=2|' in audio and audio.count('.ko: OK')==6,'audio')
    build=load('private4')
    exact(build,'package_installed=pass|original=795','package_rollback=pass|restored=795',official+'  /usr/sbin/usb_moded',
          rebuilt+'  /run/bin/baseline',pinned+'  /run/bin/candidate')
    checks={'lab-stock':3,'lab-rebuild':3,'lab-fixed':1,'phone-stock':2,'phone-rebuild':2,
            'phone-fixed':1,'unmodified-legacy':1,'unknown-board':2,'lab-restored':3}
    for name,n in checks.items():need(f'test={name}\nlist={modes(n)}\nok={name}\n' in build,name)
    for n in (2,3):exact(load('build'+str(n)),rebuilt+'  usb_moded',pinned+'  usb_moded')
    need(sha(d/package)==rpm and sha(d/'usb_moded')==pinned,'payload')
    need(load('package-final').count(rpm+'  '+package)==2,'repeat build')
    headers=json.loads((d/'headers.json').read_text())
    need(len(headers)==8,'developer inputs')
    for f,data in headers.items():need(sha(d/'headers'/f)==data['sha256'],f)
    need('libsystemd-shared-238.so: cannot open' in load('phone2'),'missing CLI library control')
    roots=[phone(load('phone'+str(i)),pid,i) for i in (3,4)]
    need(len(set(roots))==2,'reused temporary root')
    s=load('phone3')
    tokens=['scope=tmpfs','reply='+modes(1),'private_rpm=pass','temporary_rollback=pass','phone_probe_exit=0',
            'failed=0','production_rpm=test-only','config=configured','boot='+boot,'case=restored']
    for t in tokens:
        try:phone(s.replace(t,'absent',1),pid,3)
        except ValueError:continue
        raise ValueError('false positive '+t)
    return dict(boot=boot,production_pid=int(pid),production_mode='charging_only',production_developer_entries=2,
                candidate_developer_entries=1,mode_list_only=True,isolated_phone_runs=2,rpm_rollback_headers=795,
                device_root_installed=False,mode_switched=False,physical_mtp_verified=False,release_accepted=False,
                package=package,rpm_sha256=rpm,usb_moded_sha256=pinned,source='5c97987c19387f153003bb57aa722a891e868d9b',
                builder_checks=len(checks),negative_checks=len(tokens),audio=11,source_builds=2)
if __name__=='__main__':print(json.dumps(report(Path(sys.argv[1])),indent=2,sort_keys=True))
