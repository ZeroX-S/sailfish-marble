"""Derive launch prerequisites and job digests directly from release RPMs."""
import os,sys,stat,json,subprocess,hashlib
from pathlib import Path
HERE=Path(__file__).resolve().parent
ASSEMBLY=HERE.parent/'empty-image'
sys.path.insert(0,str(ASSEMBLY))
import assemble as build
from receive import checked,sha,need,LIVE
from rpmfiles import read_package,files
TASKS=['dconf-update','groupadd-user.later','hostname-setup','remove-fimage-from-fstab','remove-swap-from-fstab','setcaps-timed.sh',
       'ssu-update-repos','ssu-vendor-data-jolla-rpm-import-keys','udisks2-symlink-mount-path']
LATE=TASKS[-1]
RUNNER='/usr/bin/oneshot'
TARGET='/usr/lib/oneshot.d/'
def source(d):
    need(os.getuid()!=0 and d==d.resolve(strict=True) and d.name=='first-boot-20261219' and
         d.stat().st_mode&0o077==0 and d.parent.name=='marble-mainline','workspace')
    return d.parent/'empty-image-20261219'
def read(d):
    prev=source(d)
    _,_,_,records=build.catalog(prev)
    known=json.loads((prev/'verified.json').read_text())
    need(known['boot']==LIVE and all(s['first_start_files']==TASKS for s in known['full_runs']),'old task set')
    paths={TARGET+n for n in TASKS}|{RUNNER,'/usr/bin/add-oneshot','/usr/bin/populate-oneshot-dir','/usr/bin/groupadd-user',
            '/usr/bin/timed','/usr/sbin/mms-engine','/usr/lib/systemd/user/timed.service','/usr/lib/systemd/system/oneshot-root.service',
            '/usr/lib/systemd/system/oneshot-root-late.service','/usr/bin/ssu','/usr/bin/ssu-sysinfo','/usr/bin/hostnamectl','/usr/bin/loginctl',
            '/usr/share/ssu/board-mappings.d/10-marble.ini','/usr/libexec/marble-startup/start-hwc2-session.sh',
            '/usr/bin/dconf','/usr/share/ssu/ssu-defaults.ini','/usr/sbin/setcap','/usr/sbin/getcap'}
    items={}
    aliases=[]
    for n,r in records.items():
        rel=read_package(d.parent,r)
        if n=='buteo-mtp-qt5':
            need('groupadd-user mtp' in rel(1023)[0],'offline group assignment')
        if n=='udisks2':
            need('/usr/bin/add-oneshot --late '+LATE in rel(1024)[0],'late queue')
        for path,m,link,digest,flags in files(rel):
            if path=='/media/sdcard' or path.startswith('/media/sdcard/'):aliases.append(n)
            if path not in paths:continue
            need(stat.S_ISREG(m) and not flags&64 and len(digest)==64 and path not in items,path)
            items[path]=dict(name=n,mode=stat.S_IMODE(m),sha256=digest,header=r['header'])
    need(items.keys()==paths,paths-items.keys())
    for k,v in items.items():
        if k.startswith(TARGET) or k in (RUNNER,'/usr/bin/groupadd-user','/usr/bin/add-oneshot','/usr/bin/populate-oneshot-dir',
                                        '/usr/lib/systemd/system/oneshot-root.service','/usr/lib/systemd/system/oneshot-root-late.service',
                                        '/usr/lib/systemd/user/timed.service','/usr/share/ssu/board-mappings.d/10-marble.ini'):
            checked(d/('orig'+k),v['sha256'])
    need(not aliases,'media alias collision')
    need(b'\nexit 0\n' in (d/'orig/usr/bin/oneshot').read_bytes(),'runner semantics')
    raw=(d/'orig/usr/lib/oneshot.d'/LATE).read_text()
    need('rmdir ${OLD_MOUNT_PATH} && ln -s /run/media/${DEVICEUSER} ${OLD_MOUNT_PATH}' in raw,'alias action')
    session=checked(prev/'stock/usr/libexec/marble-startup/start-hwc2-session.sh',items['/usr/libexec/marble-startup/start-hwc2-session.sh']['sha256']).decode()
    block=session[session.index('uid=$(awk'):session.index('if systemctl is-active --quiet start-user-session.service')]
    need('groupadd -fg "$uid" defaultuser' in block and '--groups users,privileged --create-home' in block and
         block.count('/usr/libexec/marble-official/assert-lv /home home\n')==1,'user creation')
    return dict(boot=LIVE,release='5.3.0.26',initial=TASKS[:-1],late=[LATE],media_alias_owned=aliases,
            safeguards=items,user_creation=block,runner_exit_always_zero=True,hardware_started=False)
if __name__=='__main__':print(json.dumps(read(Path(sys.argv[1]).absolute()),sort_keys=True,indent=2))
