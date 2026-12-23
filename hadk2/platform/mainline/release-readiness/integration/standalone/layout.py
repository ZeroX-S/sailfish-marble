#!/usr/bin/env python3
"""Generate the offline first-boot configuration. Never talks to systemd.
Both source lists are limited by units.sh; the RPM file survey is not.
"""
import json,re,stat,sys,subprocess,hashlib
from collections import defaultdict
from pathlib import Path
from rpmfiles import need,read_package,files
from receipts import (inventory,phone,lines,exact,digest,ORIGINAL,LINKS,LIVE,SOURCE,DEVICE,BOOT)
ETC='/etc/systemd/system/'
USR='/usr/lib/systemd/system/'
QUOTA=ETC+'multi-user.target.wants/quota_nld.service'
MARK=ETC+'marble-ab-mark-successful.service.d/99-offline-trial.conf'
HOLD='[Unit]\nConditionPathExists=!/\n'
IR=ETC+'multi-user.target.wants/marble-ir.service'
SSH=ETC+'sockets.target.wants/sshd.socket'
SSU='/etc/ssu/ssu.ini'
FSTAB='/etc/fstab'
TEMPLATE='[General]\ninitialized=true\nflavour=release\nregistered=false\nrelease=\nadaptation=\ndomain=jolla\nbrand=Jolla\n'
BOOT_FILES=['/lib/modules/7.2.8-marble-hadk2/modules.dep','/usr/lib/systemd/systemd','/lib/ld-linux-aarch64.so.1']
STD='adaptation-marble-halium-official-std'
def changes():
    add={}
    for target,units in [('graphical',['droid-hal-init','marble-halium-hwc2-session']),
                          ('multi-user',['connman','ofono','sensorfwd','marble-dt2w','marble-halium-battery',
                           'marble-halium-camera','marble-halium-modem','marble-halium-physical-radio@typec',
                           'marble-halium-physical-radio@wlan','marble-halium-torch','marble-halium-vibrator']),
                          ('basic',['usb-moded'])]:
        for name in units:
            path=ETC+target+'.target.wants/'+name+'.service'
            add[path]=(ETC if name.startswith('marble-') else USR)+name.partition('@')[0]+('@' if '@' in name else '')+'.service'
    return add
def parse(lines):
    links={}; masks=set()
    for s in lines:
        if s.startswith('active_link='):
            name,target=s.split('=',1)[1].split('|')
            need(name not in links,'duplicate unit link')
            links[name]=target
        if s.startswith('mask='):masks.add(s.split('=',1)[1])
    return links,masks
def assert_delta(before,live):
    local,old=parse(before);device,new=parse(live)
    delta={p:t for p,t in device.items() if p not in local}
    need(len(local)==34 and len(device)==49,'filtered link counts')
    need({**changes(),IR:ETC+'marble-ir.service',SSH:USR+'sshd.socket'}==delta,'unexpected links')
    need({p:t for p,t in local.items() if device.get(p)!=t}=={QUOTA:USR+'quota_nld.service'},'quota diff')
    need(len(old)==3 and old<new and len(new)==14 and 'quota_nld.service' in old,'masks')
    return {ETC+name:'/dev/null' for name in sorted(new-old)}
def config(device):
    fstab='\n'.join(s[6:] for s in device if s.startswith('fstab='))+'\n'
    need(fstab=='/dev/sailfish/root / ext4 defaults,noatime 0 1\n/dev/sailfish/home /home ext4 defaults,noatime,usrjquota=aquota.user,jqfmt=vfsv0 0 2\n','LV policy')
    exact(device,'brand=Jolla','domain=sales','flavour=release','release=latest')
    return {SSU:TEMPLATE.replace('release=\n','release=latest\n').replace('domain=jolla','domain=sales'),FSTAB:fstab,MARK:HOLD}
def read_paths(d):
    names,_=inventory(d)
    table=defaultdict(list)
    count=0
    for label,row in names.items():
        tags=read_package(d.parent,row)
        if label=='mms-engine':
            need('setcap cap_net_admin+ep /usr/sbin/mms-engine' in tags(1024)[0],'mms post')
        for path,mode,target,sha,flags in files(tags):
            count+=1
            if flags&64:continue  # ghost records are not payloads
            if path.startswith(('/etc/','/usr/lib/systemd/','/usr/lib/startup/','/usr/libexec/','/usr/lib64/mce/modules/','/usr/share/ssu/','/usr/share/halium-overlay/')) or path in BOOT_FILES+['/android','/apex','/vendor','/system','/home']:
                table[path].append((label,mode,target,sha))
    need(count==44637,'rpm file count')
    return names,table,count

def one(table,path):
    need(len(table.get(path,()))==1,'missing or shared '+path)
    return table[path][0]
def regular(table,path):
    label,mode,link,sha=one(table,path)
    need(stat.S_ISREG(mode) and not link and re.fullmatch('[a-f0-9]{64}',sha),path)
    return label,sha

def packaged_text(d,names,table,paths):
    # bsdtar never extracts to a filesystem. Bind bytes to the archived
    # SHA-256, package and file table before using them as fixture inputs.
    results={}
    for path in paths:
        owner,h=regular(table,path)
        package=d.parent/names[owner]['relative']
        need(package.stat().st_size<8000000 and digest(package)==names[owner]['sha256'],owner)
        payload=subprocess.check_output(['bsdtar','-xOf',str(package),'.'+path],timeout=6)
        need(len(payload)<32000 and hashlib.sha256(payload).hexdigest()==h,path)
        results[path]=payload.decode()
    return results

def validate(d,names,table):
    phone(d)
    live=lines(d/SOURCE,LIVE)
    reference=lines(d/'phone-links.log',LINKS)
    original=lines(d/'before-links.log',ORIGINAL)
    masks=assert_delta(original,reference)
    for path in [SSU,ETC+'marble-ir.service.d/90-quarantine.conf','/etc/modprobe.d/90-marble-ir-quarantine.conf',
                 '/etc/mce/91-marble-dt2w.ini',ETC+'marble-dt2w.service.d/90-mce-policy.conf']:
        regular(table,path)
    for ref in [original,reference,live]:
        checks=[s.split('  ',1) for s in ref if re.match(r'^[0-9a-f]{64}  /',s)]
        need(len(checks)==(6 if ref is live else 4),'checksum sample')
        for h,path in checks:need(regular(table,path)[1]==h,'device and candidate '+path)
    for path in ['/vendor','/system','/apex']:
        need(one(table,path)[2]=='/android'+path,'Android path')
    need('/android' not in table and FSTAB not in table,'mount layout changed')
    need(one(table,USR+'default.target')[2]=='graphical.target','default target')
    need(one(table,ETC+'quota_nld.service')[2]=='/dev/null','quota service must remain masked')
    need(one(table,USR+'actdead-pre.target.wants/sshd.socket')[2]=='../sshd.socket','unexpected SSH wiring')
    need(one(table,USR+'multi-user.target.wants/marble-ir.service')[2]=='../marble-ir.service','IR vendor link')
    need(one(table,ETC+'graphical.target.wants/marble-ab-mark-successful.service')[2]=='../marble-ab-mark-successful.service','AB link')
    init=Path(__file__).resolve().parents[2]/'kernel/rescue/init'
    need(digest(init)=='63ba890250ebd2a536ce25d8493098ebabf244eb0c61f70cff58c559dcab3ea3','init input')
    script=init.read_text()
    pins={path:regular(table,path)[1] for path in BOOT_FILES}
    need(all(script.count(h)==1 for h in pins.values()),'early boot identities')
    need(script.index('bb touch /run/marble-hardware')<script.index('exec /bin/busybox switch_root'),'boot marker')
    files_in=config(lines(d/'device.log',DEVICE))
    # Also suppress the vendor actdead socket. No modification of the phone's SSH setup.
    masks[ETC+'sshd.socket']='/dev/null'
    masks[ETC+'sshd.service']='/dev/null'
    for path in list(masks)+list(changes())+[MARK,SSH,IR]:
        need(path not in table and path not in parse(original)[0],path+' conflicts')
    providers={path:regular(table,target)[0] for path,target in changes().items()}
    parts={'files':files_in,'mkdir':['/android'],'wants':changes(),'mask':masks,'omit':{IR:'quarantined',SSH:'private-device-only'},
           'remove_if_equal':{QUOTA:USR+'quota_nld.service'}}
    return parts,providers,pins

def payload_checks(d,names,table):
    mod='/etc/modprobe.d/90-marble-ir-quarantine.conf'
    gate=ETC+'marble-ir.service.d/90-quarantine.conf'
    mce='/etc/mce/91-marble-dt2w.ini'
    double=ETC+'marble-dt2w.service.d/90-mce-policy.conf'
    mount='/usr/libexec/marble-official/mount-android'
    graphic=ETC+'marble-halium-hwc2-session.service'
    selected=packaged_text(d,names,table,[mod,gate,mce,double,SSU,mount,graphic])
    need(selected[SSU]==TEMPLATE,'unrecognized SSU default')
    exact(selected[mod].splitlines(),'blacklist ir_spi','install ir_spi /bin/false')
    exact(selected[gate].splitlines(),'ConditionPathExists=!'+mod)
    exact(selected[double].splitlines(),'ConditionPathExists=!'+mce)
    exact(selected[mce].splitlines(),'ControlPath=/sys/bus/spi/drivers/goodix-berlin-spi/spi0.0/power/wakeup',
          'EnableValue=enabled','DisableValue=disabled')
    exact(selected[mount].splitlines(),'partitions=/var/lib/marble-halium/partitions',
          'publish "$root" /android','touch "$stage/mounted"','mount_partition "$partitions/vendor" "$root/vendor"',
          'mount_partition "$partitions/odm" "$root/odm"','mount_partition "$partitions/system" "$stage/lower"')
    exact(selected[graphic].splitlines(),'After=droid-hal-init.service','RequiresMountsFor=/home',
          'Before=start-user-session.service','ConditionPathExists=/run/marble-hardware')
    return selected

def build(d):
    names,table,count=read_paths(d)
    parts,providers,pins=validate(d,names,table)
    selected=payload_checks(d,names,table)
    # Unit lists are collected by an explicit filter, not a full systemd graph.
    return dict(schema=1,scope='offline-trial-only',source_boot=BOOT,
                package_header_count=len(names),package_file_rows=count,boot_files=pins,
                payload_sha256={k:hashlib.sha256(v.encode()).hexdigest() for k,v in selected.items()},
                source_unit_count=49,observed_unit_count=34,provider=providers,
                required_targets={k:regular(table,k)[1] for k in sorted(set(parts['wants'].values()))},
                ssudefault=hashlib.sha256(TEMPLATE.encode()).hexdigest(),profile=parts,
                merged=False,started=False,physical=False,acceptance=False)
if __name__=='__main__':
    print(json.dumps(build(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))

