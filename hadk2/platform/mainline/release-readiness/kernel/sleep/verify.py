"""Reject stale counters, delivery without sleep and unproved resume handoff."""
from pathlib import Path
import hashlib,json,re,runpy,sys
here=Path(__file__).resolve().parent
api=runpy.run_path(str(here/'run.py')); check=api['check'];sha=api['sha']
boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def exact(s,*words):
    for w in words:check(s.splitlines().count(w)==1,w)
def one(s,pattern):
    found=re.findall('^'+pattern+'$',s,re.M)
    check(len(found)==1,pattern)
    return found[0]
def series(s,pattern):
    return [int(x) for x in re.findall('^'+pattern+'$',s,re.M)]
def safe(s):
    exact(s,'kernel=7.2.8-marble-hadk2|scope=virtual','rtc=rtc-pl031 9010000.pl031','wakeup=enabled',
          'modes=freeze mem disk|sleep=[s2idle]','stage=before|success=0|failed=0|irq=','suspend_rc=0')
    for token in ('Kernel panic','Oops: ','BUG: ','WARNING: CPU:','guest_timeout','Unknown symbol',
                  'processes aborted','tasks refusing to freeze','Unable to handle kernel','rpmdb: error','error: Failed'):
        check(token not in s,token)
    check('reboot: Power down' in s,'QEMU incomplete')
def client(s,cancel=False):
    safe(s)
    exact(s,'test_idle=marble_virt_wfi','default_idle=none','dsme_rc=0','alarm_after=clear',
          '/usr/lib64/libiphb.so.0.0.0: OK','/run/listener: OK')
    check(s.splitlines().count('/usr/sbin/dsme-server: OK')==(3 if 'variant=rpm' in s else 1),'server checks')
    pid=one(s,r'dsme_server=(\d+)')
    exact(s,'peer='+pid+'|uid=0|client=100000','armed=5-7|cancel='+str(int(cancel)),
          'stage=after|success='+str(int(not cancel))+'|failed=0|irq=')
    t,m,delta,ready,flags=map(int,one(s,r'elapsed_ms=(\d+)\|monotonic_ms=(\d+)\|suspended_ms=(-?\d+)\|ready=(\d+)\|events=(\d+)'))
    check(t-m==delta and ready==flags==int(not cancel),'client interval')
    for cpu in range(2):
        counts=series(s,fr'cpu={cpu}\|s2idle=(\d+)')
        check(len(counts)==2 and counts[0]==0 and (counts[1]>0)==(not cancel),'idle entries')
    if cancel:
        exact(s,'done=cancel','action=cancel|direct_alarm=0')
        check(t>=8000 and abs(delta)<80 and 'notified=' not in s and 'PM: suspend entry' not in s,'cancellation')
        return t
    exact(s,'done=iphb')
    delay=int(one(s,r'notified=(\d+)\|bytes=8'))
    check(4700<=t<=9500 and 3000<=delta<=8300 and 4<=delay<=9 and abs(t-delay*1000)<1200,'timing window')
    check('PM: suspend entry (s2idle)' in s and 'PM: suspend exit' in s,'kernel markers')
    check(s.count('IPHB: timerfd alarm: triggered')==1,'timerfd')
    check(re.search(r'IPHB: wakeup delay [567]$',s,re.M),'timer armed')
    vec=[int(a)+int(b) for a,b in re.findall(r'^\s*\d+:\s+(\d+)\s+(\d+)\s+GICv3\s+34 Level\s+rtc-pl031$',s,re.M)]
    check(len(vec)==4 and vec[0]==0 and vec[2]-vec[1]==1 and vec[2]==vec[3],'RTC irq delta')
    return dict(pid=int(pid),elapsed_ms=t,monotonic_ms=m,sleep_ms=delta,server_seconds=delay,irq_delta=vec[2]-vec[1])
def ws(s,key):
    cells=one(s,re.escape(key)+r'\s+([\d\s]+?)').split()
    check(len(cells)==9,'wakeup source columns: '+key)
    return list(map(int,cells))
def integrated(s,delay=False,rpm=False,timing=False):
    result=client(s)
    exact(s,'action=mce|direct_alarm=0','before_lock=clear','mce_model=auto|guard=held|autosleep=freeze|success=0',
          'mce_model=auto|guard=released|autosleep=off|success=1','wakeup_delta=1|mce_received=1|dsme_alarm=1|rtc_irq=1',
          'resume_lock=mce_cpu_keepalive|rtc_lock=clear','locks_at_end=','/usr/lib64/mce/modules/cpu-keepalive.so: OK',
          '/usr/libexec/marble-official/mce/mce: OK','plugin_active='+('rpm' if rpm else 'earlier' if timing else 'protected'))
    check('mce_cpu_keepalive' in one(s,r'locks_after_resume=(.+)').split(),'handoff')
    check('mce_rtc_wakeup' not in one(s,r'locks_after_resume=(.+)').split(),'rtc blocker')
    initial=one(s,r'prior_notifications=(\d+)\|triggers=(\d+)\|rtc=(\d+)')
    final=one(s,r'later_notifications=(\d+)\|triggers=(\d+)\|rtc=(\d+)')
    check(all(int(b)-int(a)==1 for a,b in zip(initial,final)),'handoff count')
    check(re.search('got keepalive wakeup from [^\\n]*pid='+str(result['pid'])+' uid=0',s),'MCE peer')
    check(20<int(one(s,r'released_lock=pass\|polls=(\d+)'))<80,'release')
    check(abs(int(one(s,r'backend_suspended_ms=(\d+)'))-result['sleep_ms'])<=30,'MCE timing')
    flags=re.findall(r'^watch_fd=\d+\|events=([0-9a-fA-F]+)\|target=(.+)$',s,re.M)
    check(len(flags)>=2 and [(int(flag,16),name) for flag,name in flags if int(flag,16)&0x20000000]==[(0x20000019,'anon_inode:[timerfd]')],'EPOLLWAKEUP scope')
    for name in ('[timerfd]','eventpoll','mce_cpu_keepalive','mce_rtc_wakeup','dsme_rtc_input'):
        values=ws(s,'wake_stat='+name)
        check(values[0]>=1 and values[4]==0,name+' inactive')
    if delay:
        exact(s,'consumer=stopped|pid='+str(result['pid']),'consumer=continued')
        held=ws(s,'pending_ws=[timerfd]')
        check(held[0]>=1 and held[1]>=1 and held[4]>=300,'queued alarm not retained')
        check(s.index('consumer=stopped')<s.index('pending_ws=[timerfd]')<s.index('consumer=continued'),'order')
        result.update(pending_active_ms=held[4])
    else:check('consumer=stopped' not in s,'unexpected delay')
    if timing:
        check('wakeup delay 6\n' in s and 'wakeup delay 7\n' not in s,'whole-second delay')
        if rpm:exact(s,'package_revision=4|digest=b9981e4c9dbb290ed4ca84b2401a934a8187db4f662c4fc2e23f6cd0f21a298d')
        result['adjustment_reported']='whole-second timerfd delay: 6' in s
    if rpm:
        exact(s,'upgrade=verified|before=795|after=796|loaded=0|changed_module_lines=1',
              '/usr/lib64/dsme/marble-iphb.so: OK','/usr/libexec/marble-usb/usb_moded: OK',
              'rollback=verified|headers=795|hashes=9|new_files=0')
        check(s.index('upgrade=verified')<s.index('action=mce')<s.index('released_lock=pass')<s.index('rollback=verified'),'transaction order')
        exact(s,'dsme_loader=/usr/lib64/dsme/startup.so|mapped=1')
        result['rollback_headers']=795
    return result
def control(text):
    check('variant=reference' in text and 'events=19|target=anon_inode:[timerfd]' in text and
          'events=20000019' not in text and 'consumer=stopped' in text,'control input')
    check('consumer=continued' not in text and 'suspend_rc=0' not in text,'control recovered')
    first=text.index('PM: suspend entry (s2idle)')
    resume=text.index('PM: suspend exit',first)
    second=text.index('PM: suspend entry (s2idle)',resume)
    check(first<resume<second<text.index('guest_timeout=1'),'control immediate re-entry')
def physical(d):
    cap=(d/'capability.log').read_text()
    exact(cap,'boot='+boot,'end='+boot,'server=328','block_suspend=1|wake_alarm=1',
          'timerfd_clock=8|wake_flag=0','success=0','failed=0')
    phone=(d/'device.log').read_text()
    match=(d/'phone-match.log').read_text()
    for s in (phone,match):
        exact(s,'boot='+boot,'end='+boot,'failed=0','read=/sys/power/suspend_stats/success|0',
              'read=/sys/power/suspend_stats/fail|0')
    exact(phone,'kernel=7.2.8','read=/sys/power/mem_sleep|s2idle [deep]',
          'read=/sys/devices/system/cpu/cpuidle/current_driver|psci_idle',
          'read=/sys/class/rtc/rtc0/device/power/wakeup|enabled',
          'missing=/sys/power/wake_lock','missing=/sys/power/wake_unlock','missing=/sys/power/autosleep')
    check('rtc-pm8xxx' in phone and 'mce_loaded=yes' in match,'hardware data')
    rows=re.findall(r'^idle=cpu(\d+)/cpuidle/state1\|name=cpu-sleep-[01]-0\|s2idle=0$',phone,re.M)
    check(rows==list('01234567'),'cpu inventory')
    for row in re.findall(r'^[0-9a-f]{64}  /[^\n]+$',phone+match,re.M):
        h,path=row.split()
        check(h in (here/'dsme.sh').read_text(),'identity '+path)
    check(len(re.findall(r'^[0-9a-f]{64}  /[^\n]+$',phone+match,re.M))==5,'identity count')
def report(d):
    physical(d)
    def log(name):return (d/(name+'.log')).read_text()
    for name,h in {**{key+'.so':h for key,h in api['plugins'].items()},
        'listener':'bcb3ca06bf5a9b6077f15abcf368a331571d2d0bc7b31b7ca38706d8a694bc67',
        'automatic':'cf03b32f3907da4b2349294474377ef6c214b6754690a0a4b12a1b49f9be3769',
        'delayed':'48c903a8592b5b5d77435b28976a7ade727eb8ebcbdc22f20fd5050617ab3bf1',
        'wfi.ko':'923011740a7185ad589b0c7d35bcccad169b7829b373ac9204ab403b0e5435ba',
        'rpm/updated.rpm':'2c6d8dad8ad4e763d4ae022444309c47efe3474982e3c74db13c1f811ffc9e69',
        'rpm/previous.rpm':'697abc43888bc0f4a28ee8e8ba288ede6fec96b4585d16b0b4aed758895f2fcb'}.items():
        check(sha((d/name).read_bytes())==h,name)
    check(log('pack2').count(sha((d/'rpm/updated.rpm').read_bytes())+'  updated.rpm')==2,'repeat package')
    old=(here.parents[1]/'thermal/modules.conf').read_text()
    new=(d/'rpm/payload/etc/dsme/modules.conf').read_text()
    check(old.replace('\niphb.so\n','\nmarble-iphb.so\n')==new and len(new.splitlines())==22,'service list')
    for n in (1,2):
        s=log('rtc'+str(n))
        safe(s);exact(s,'pl031_cycle=pass','stage=after|success=1|failed=0|irq=')
        check('alarm=' in s and 'PM: suspend entry (s2idle)' in s and 'test_idle=' not in s,'direct alarm')
        control(log('slow-reference'+str(n)))
    notime=log('plain1')
    check('default_idle=none' in notime and 'suspended_ms=0|ready=1' in notime and
          'suspend_rc=14' in notime and 'test_idle=' not in notime,'clock control')
    check('guest_timeout=1' in log('auto2') and 'guest_timeout=1' in log('paired5'),'unprotected timeout')
    check(log('paired5').count('PM: suspend entry (s2idle)')>1,'original re-entry')
    check('.......T.    /etc/dsme/modules.conf' in log('rpm1') and 'suspend_rc=1' in log('rpm1'),'timestamp control')
    cancels=[client(log('cancel'+str(i)),True) for i in (1,2)]
    freeze=[client(log('iphb'+str(i))) for i in (4,5)]
    tests={}
    for name in ('protected2','protected3','protected4','slow-protected1','slow-protected2','slow-protected3','slow-protected4','rpm4','rpm5','slow-rpm3','slow-rpm4'):
        tests[name]=integrated(log(name),name.startswith('slow-'),'rpm' in name)
    s=log('slow-rpm4')
    cases=['action=mce','wakeup_delta=1','later_notifications=','test_idle=','backend_suspended_ms=','consumer=continued',
           'wake_stat=[timerfd]','pending_ws=[timerfd]','locks_at_end=','resume_lock=','released_lock=','alarm_after=clear',
           'events=20000019','done=iphb','dsme_loader=','plugin_active=rpm','cpu=1|s2idle=1','rollback=verified','upgrade=verified',
           'stage=after|success=1','suspend_rc=0','elapsed_ms=','notified=','dsme_rc=0','prior_notifications=']
    for key in cases:
        try:integrated(s.replace(key,'missing-marker',1),True,True)
        except ValueError:continue
        raise ValueError('accepted missing '+key)
    return dict(boot=boot,physical_kernel='7.2.8',physical_sleep_count=0,phone_plugin_changed=False,
                scope='QEMU virt PL031 and WFI only',candidate='7.2.8-marble-hadk2',controls_reentered=2,
                plain_clock_control='rejected',cancellation_ms=cancels,explicit_freeze=freeze,observations=tests,
                checked=len(tests),delayed=sum('pending_active_ms' in row for row in tests.values()),
                rpm_rollbacks=sum('rollback_headers' in row for row in tests.values()),negative_checks=len(cases),
                plugin_sha256=api['plugins']['protected'],updated_rpm=sha((d/'rpm/updated.rpm').read_bytes()),
                hardware_wake_verified=False,deadline_guaranteed=False,release_accepted=False)
if __name__=='__main__':print(json.dumps(report(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
