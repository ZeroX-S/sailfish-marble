"""Check service ownership and project class expansion, never start a guest."""
from pathlib import Path
import collections,sys,json
from plan import BOOT,need,old,render,START,POST,SELECT,IPA,DEDICATED,INIT,HALIUM,sha
CATALOG='8747756949df1254d74505f01e619f50386c0a9b8ab3ed49f59fc1852da5b625'
LATE='e6ef112081402a4dcee08ccb58e4762ab557e246d84738c7439ecb4dd7277b5d'
def exact(s,*expected):
    rows=s.splitlines()
    for x in expected:need(rows.count(x)==1,x)
def catalog(d):
    logs=(d/'init-catalog-20261219-082944.log').read_bytes()
    need(sha(logs)==CATALOG,'service capture')
    data=logs.decode()
    extra=(d/'init-late-20261219-083103.log').read_bytes()
    need(sha(extra)==LATE,'exception capture')
    late=extra.decode()
    for f in [data,late]:exact(f,'boot='+BOOT+'|init=1445','end='+BOOT+'|init=1445')
    exact(late,'service|vendor_flash_recovery|/vendor/bin/install-recovery.sh','not_executable=/vendor/bin/install-recovery.sh',
          'not_executable=/system/bin/app_process64','not_executable=/system/bin/app_process32',
          'executable=/vendor/bin/poweroffm64','start|poweroffm64|','effective=poweroffm64|','effective=vendor_flash_recovery|')
    ex=late.split('begin=/init.environ.rc\n',1)[1].split('finish=/init.environ.rc\n',1)[0]
    need(ex=='on|early-init|\n','extra service declaration')
    files=[x[10:] for x in data.splitlines() if x.startswith('unit_file=')]
    need(len(set(files))==len(files)==215,'init sources')
    states=dict(x[4:].split('|') for x in data.splitlines() if x.startswith('svc='))
    need(collections.Counter(states.values())=={'running':23,'stopped':11,'restarting':2},'init.svc counts')
    need({k for k,v in states.items() if v=='restarting'}=={'vendor.boot-hal-1-2','vendor.ipacm'},'restarts')
    regs={};duplicates=[]
    for ln in data.splitlines():
        if not ln.startswith('rule='):continue
        name,prog,classes,dis,once,override,critical,interfaces,origin=ln[5:].split('|')
        need(origin in files and name,ln)
        if name in regs:
            duplicates.append(dict(service=name,second_overrides=override=='1'))
            if override!='1':continue
        regs[name]=dict(file=origin[1:],classes=classes.split(','),disabled=int(dis),once=int(once),
                        critical=int(critical),interfaces=int(interfaces),exe=prog)
    need(len(duplicates)==5 and len(regs)==234,'declarations')
    for k,v in DEDICATED.items():
        need(regs[v]['file']==k and 'hal' in regs[v]['classes'] and v not in states and not regs[v]['disabled'],v)
    need(regs['vendor.boot-hal-1-2']['file']==START and regs['vendor.ipacm']['file']==IPA,'primary conflicts')
    need(regs['health-hal-2-1']['classes']==['hal','charger'] and not regs['health-hal-2-1']['interfaces'],'missing health')
    need('health-hal-2-1' not in states and regs['zygote']['critical'],'late service flags')
    # The list includes declarations with no init.svc property (not proof of
    # absence) and does not assume that conditional triggers will be evaluated.
    actions=[x.split('=',1)[1] for x in data.splitlines() if x.startswith(('launch=','execute='))]
    for row in ['post-fs-data@exec@/'+POST+'@/'+HALIUM,'post-fs@start@vendor.ipacm@/'+IPA,
                'boot@class_start@hal@/'+INIT,'boot@class_start@core@/'+INIT,
                'nonencrypted@class_start@main@/'+INIT,'nonencrypted@class_start@late_start@/'+INIT,
                'charger@start@poweroffm64@/vendor/etc/init/minidump.rc']:
        need(row in actions,row)
    need(not [s for s in actions if any('@'+k+'@' in s for k in DEDICATED.values())],'named dependency')
    after=render(old(d)[0])
    need(all(b'    disabled\n' in after[k] for k in DEDICATED),'guard coverage')
    groups={}
    for name in ['hal','core','main','late_start']:
        before=sorted(k for k,rule in regs.items() if k not in states and name in rule['classes'] and not rule['disabled'])
        kept=[k for k in before if regs[k]['file'] not in SELECT]
        groups[name]=dict(before=len(before),held=sorted(set(before)-set(kept)),remaining=len(kept),unobserved=kept)
    need([g['before'] for g in groups.values()]==[66,8,32,19],'class drift')
    need(set(groups['hal']['held'])==set(DEDICATED.values()),'uncovered duplicate')
    need('vendor_flash_recovery' in groups['main']['unobserved'] and 'poweroffm64' in groups['late_start']['unobserved'],'hazard coverage')
    return dict(files=len(files),initial_import_checked_separately=True,declared=239,consolidated=len(regs),duplicates=duplicates,
                property_counts=dict(collections.Counter(states.values())),groups=groups,
                branches=[s for s in actions if s.startswith(('boot@','nonencrypted@','early-boot@','post-fs-data@','charger@','property:sys.boot_completed=1@'))],
                hardware_owners=list(DEDICATED.values()),firmware_changes_allowed=False,
                system_boot_tested=False,approved_for_deployment=False)
if __name__=='__main__':print(json.dumps(catalog(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
