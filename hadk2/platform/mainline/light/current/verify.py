"""Reconcile staged files, two private wake cycles per run, activation and the undo guard."""
from pending import render,src,need,bundle,sha,Path
import sys,os,re,runpy,json
from check import simulated,BOOT,items
OLD='54d65b6a3caea6884d966c989b9713c8ba9f5d3db40b0644467c538a0f2029a3'
NEW='3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e'
HDR='adaptation-marble-mce-display-1.122.7-2.aarch64|2c2c89528272bbe6ed9bf48c037e1128f34931c7'
def confirm(d):
    prior=d.parent/'brightness-20261219'
    rpm=sha((prior/'pack2/display.rpm').read_bytes())
    need(rpm=='90add40ee10646d448c267239a30541002109e71e16abf93a89a91d4d5f0c05c','package')
    def read(k):return (d/(k+'.log')).read_text()
    pairs={'private':bundle(d),'fromdisk':runpy.run_path(str(src/'delay.py'))['emulate'](prior,'installed')}
    for tag,(data,script) in pairs.items():
        need((d/(tag+'.tar')).read_bytes()==data and (d/(tag+'.sh')).read_text()==script,'test identity')
        text=read(tag)
        simulated(text,0)
        items(text,BOOT,'phone_probe_exit=0|','cleanup=0\n','mce=335|start=301','lipstick=14607|start=4401')
        need(text.count('display=4\n')==2 and text.count('failed=0\n')==2,'existing services')
    items(read('private'),'wrong_base=refused','99-marble-light.conf: FAILED','private_header='+NEW)
    items(read('fromdisk'),'case=installed|sha=cf66b2a0dec88b72131f7ac84cf0fdc25af8aca3a402170bb2192b909591bcb8|driver=tmpfs|ui=private')
    for action in ('test','install','verify','remove'):
        need((d/(action+'.sh')).read_text()==render(d,action),'stage command')
        if action=='remove':continue
        log=read(action)
        items(log,'rpm='+HDR+'|mode='+action,'rules=1|routes=1','failed=0\n','identity=mce|pid=335|ticks=301',
           'cleanup=0|screen=4|end='+BOOT,'phone_probe_exit=0|')
        rows=re.findall(r'^(?:identity|owner)=[^\n]+$',log,re.M)
        if action=='test':baseline=rows
        need(len(rows)==15 and baseline==rows,'service identities')
    items(read('install'),'preflight=ok|before=799|sha='+OLD,'installed=800|sha='+NEW+'|removal_simulated=1|reload=0|activation=0')
    items(read('verify'),'verified=800|sha='+NEW+'|pending=1|brightness=95|mce=335')
    first=(d.parent/'halium-loops-20261219/root-session/intact.log').read_text()
    live=read('boundary')
    expected=first.replace('headers=799\n','headers=800\n').replace(OLD,NEW)
    need(live==expected+'trace=nop:0|wifi=1|panel=4|suspend=0|pending_rpm_verified=1\nnew_header='+HDR+'\nunique=799\n','pre/post continuity')
    state=read('services')
    items(state,'fingerprint='+NEW,'display=installed','level=v i 95','override=b false',
          'service=mce|MainPID=335|Result=success|NRestarts=0|ActiveState=active|NeedDaemonReload=yes|',
          'remaining=0|failed=0|power=4|gpu=suspended|slpi=running|suspend=0')
    modules=read('module')
    items(modules,'module=mce|state=pending|pid=335|path=/usr/lib64/marble-als/display.so','activation_probe=complete|unmet=9',
          'battery_temperature=i -9999','memory=s "unknown"','module=sensorfwd|state=active|pid=28900')
    units=read('units')
    items(units,'CanReload=no','NeedDaemonReload=yes','NRestarts=0','current_display=75952acfab7ee45073b491775511756a33e68efb854f7c6dd87eecf867200f96',
         'disk_display=cf66b2a0dec88b72131f7ac84cf0fdc25af8aca3a402170bb2192b909591bcb8',
         'BindReadOnlyPaths=-/usr/lib64/marble-als/display.so:/usr/lib64/mce/modules/display.so',
         'ExecStart=/usr/libexec/marble-als/mce --systemd','fs=/|type=ext4|','fs=/home|type=ext4|',
         'wireless=1|panel=4|failed=0')
    deps=read('dependency2')
    need(deps.count('|state=active\n')==7 and '|dependency=' not in deps,'service graph')
    items(deps,'RequiredBy=\n','BoundBy=\n','ConsistsOf=\n','get_tklock_mode=s "locked"','NRestarts=0')
    probe=read('condition')
    items(probe,'piece=policy|state=pending','piece=display|state=pending','piece=memory|state=pending',
         'memory=s "unknown"|watchers=0','unmet=5|end='+BOOT)
    evaluate=runpy.run_path(str(src.parent/'release-readiness/integration/android-init/progress.py'))['evaluate']
    android=evaluate(read('current-android'),BOOT,'1417')
    need(android==json.loads((d/'android.json').read_text()) and not android['ready'] and
         android['checks']['core_processes_stable'] and android['pending_jobs']==[2]*4,'Android post-data')
    return dict(boot=BOOT,rpm=HDR.split('|')[0],sha256=rpm,prior=OLD,current=NEW,headers=800,unique=799,removed_in_ram=True,
        rpm_before=799,wrong_base_refused=True,isolated_panel_on=4,isolated_panel_off=4,prewrite_before_ack=0,
        pending_conditions=9,brightness=95,unchanged_processes=15,failed_units=0,mce_pid=335,active=False,
        android_current={k:android[k] for k in ('ready','boot_wait','health_wait','boot_errors','window_s','pending')},
        real_wake_tested=False,audio=11,installed=True,system_rollback_executed=False,release_accepted=False)
if __name__=='__main__':
    print(json.dumps(confirm(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
