#!/usr/bin/env python3
"""Classify (never waive) every line of rpm -Va on the fresh test root.
Recompute the two scriptlet-managed defaults independently from the RPMs.
"""
import json,re,sys,hashlib,subprocess
from pathlib import Path
from collections import Counter,defaultdict
from receipts import BOOT,inventory,need,exact,lines,digest
from rpmfiles import files,read_package
ROOT='/etc/sailjail/permissions/Base.permission'
LOGIN='/etc/login.defs'
MMS='/usr/sbin/mms-engine'
TIMED='/usr/bin/timed'
ONCE='/usr/lib/oneshot.d/setcaps-timed.sh'
COVER='/usr/libexec/marble-cover-alpha/sailjail-base'
RULE=b'env QT_QPA_GENERIC_PLUGINS=marblecoveralpha\n'
MARKER=b'# adaptation-marble-halium-cover-alpha manages the following line\n'
def sha(x):return hashlib.sha256(x).hexdigest()
def sha_entries(rows):return {p:h for h,p in (s.split('  ',1) for s in rows if re.match(r'^[a-f0-9]{64}  /',s))}
def classify(remaining,owners):
    result=[]
    for row in remaining:
        flags=row[:9]; f=row.split()[-1]
        need(f in owners,'no package '+f)
        providers=owners[f]
        if flags=='.......T.':
            need(f.startswith('/etc/skel/') or f in ('/usr/share/ssu/ssu-defaults.ini','/usr/share/ssu/board-mappings.d/10-marble.ini'),f)
            reason='mtime'
        elif row[11]=='g':
            need(all(r['ghost'] for r in providers),f)
            reason='ghost_metadata'
        elif f in (LOGIN,ROOT) and flags=='S.5....T.':reason='scriptlet_content'
        elif f in ('/var/lib/sailfish-fpd','/var/lib/sailfish-fpd/templates') and flags in ('......G..','.....UG..'):
            need(all(r['group']=='system' for r in providers),f)
            reason='temporary_nss'
        elif f=='/var/log/journal' and flags=='.M....G..':reason='journal_setup'
        elif f==MMS and flags=='........P':reason='file_capability'
        else:raise ValueError(row)
        result.append(dict(row=row,category=reason,providers=[r['name'] for r in providers]))
    return result
def verify(d):
    rows=lines(d/'results/standalone/root3-report/all.verify','dac511751f1c4b982652dd4c1bc1de3aa815dea2ebff308767175cef04b7b74d')
    phone=lines(d/'marble-defaults-20261219-052923.log','34dcd2ce07c3113f9d5b0b3251eebd3c086135bfcad0947159281508e7a0fb6f')
    policy=lines(d/'marble-metadata-20261219-053014.log','c8c1bca4a2e31240c33c10ad06e1b2e3785628268cf3a219ba69efb285e00a9b')
    for log in (policy,phone):need(log[0]=='boot='+BOOT and log[-1]=='end='+BOOT,'phone changed')
    a=sha_entries(phone);b=sha_entries(policy)
    need(a[ROOT]==b[ROOT] and len(a)==6 and len(b)==3,'file samples')
    wanted=set(a)|set(b)|{r.split()[-1] for r in rows}
    names,_=inventory(d)
    owners=defaultdict(list);post={}
    for name,rec in names.items():
        t=read_package(d.parent,rec)
        if name in ('user-managerd','systemd','mms-engine','timed-qt5','adaptation-marble-halium-cover-alpha'):
            post[name]=t(1024)[0]
        for (path,mode,target,h,fl),user,group in zip(files(t),t(1039),t(1040),strict=True):
            if path in wanted:owners[path].append(dict(name=name,sha=h,user=user,group=group,ghost=bool(fl&64)))
    report=classify(rows,owners)
    counters=Counter(row['category'] for row in report)
    need(counters==dict(mtime=23,ghost_metadata=10,scriptlet_content=2,temporary_nss=3,journal_setup=1,file_capability=1),'scope')
    def read(f):
        item,=owners[f];pkg=names[item['name']];file=d.parent/pkg['relative']
        need(pkg['bytes']<8_000_000 and digest(file)==pkg['sha256'],f)
        data=subprocess.check_output(['bsdtar','-xOf',str(file),'.'+f],timeout=5)
        need(sha(data)==item['sha'],f)
        return data
    need('USERDEL_CMD' in post['user-managerd'] and '/usr/sbin/userdel_local.sh' in post['user-managerd'].replace(r'\/','/') and
         '/etc/login.defs' in post['user-managerd'],'user-managerd')
    new,count=re.subn(br'(?m)^#USERDEL_CMD.*',b'USERDEL_CMD /usr/sbin/userdel_local.sh',read(LOGIN))
    need(count==1 and sha(new)==a[LOGIN],'user removal command')
    base=read(ROOT);helper=read(COVER)
    need(base.endswith(b'\n') and RULE not in base and COVER+' install' in post['adaptation-marble-halium-cover-alpha'],'base policy')
    need(MARKER[:-1] in helper and RULE[:-1] in helper and b'''{ cat "$base"; printf '%s\\n%s\\n' "$marker" "$rule"; }''' in helper,'package helper')
    actual=base+b'\n'+RULE
    need(sha(actual)==a[ROOT] and b'QT_QPA_GENERIC_PLUGINS' not in base,'unexplained phone file')
    stripped=b''.join(l for l in base.splitlines(True) if l.strip())
    effective=b''.join(l for l in stripped.splitlines(True) if not l.lstrip().startswith(b'#'))
    exact(policy,'cover=1','marker=0','bytes='+str(len(actual)),'stripped='+sha(stripped),'effective='+sha(effective))
    prior=d.parent/'combined-20261219/reports'
    need(base==(prior/'lab10-install/before.permission').read_bytes(),'pristine policy')
    need(base+b'\n'+MARKER+RULE==(prior/'lab9-upgrade/before.permission').read_bytes(),'legacy policy')
    for f in (MMS,TIMED,ONCE,'/usr/lib/systemd/user/timed.service','/usr/lib/systemd/user/mms-engine.service'):
        need(sha(read(f))==(a|b)[f],f)
    need('chgrp systemd-journal' in post['systemd'] and 'chmod g+s' in post['systemd'],'journal initialization')
    exact(phone,'metadata=/var/log/journal|mode=2755|uid=0|gid=190','getcap='+MMS+'|value=empty',
          'getcap='+TIMED+'|value=empty','timed_oneshot=absent')
    need('setcap cap_net_admin+ep '+MMS in post['mms-engine'],'MMS script')
    need('add-oneshot --now setcaps-timed.sh' in post['timed-qt5'] and b'setcap cap_sys_time+ep /usr/bin/timed' in read(ONCE),'time script')
    exact(policy,'CapPrm:0000000000000000','CapEff:0000000000000000','CapAmb:0000000000000000','absent=mms-engine')
    need(any(x.startswith('process=timed|') and x.endswith('|exe=/usr/bin/timed') for x in policy),'timed identity')
    return dict(boot=BOOT,lines=len(rows),distinct_paths=len({row.split()[-1] for row in rows}),
                categories=counters,classification=report,device_default_hashes={LOGIN:a[LOGIN],ROOT:a[ROOT]},
                expected_new_root={LOGIN:a[LOGIN],ROOT:sha(base+MARKER+RULE)},phone_file_caps_empty=[TIMED,MMS],
                timed_effective_capabilities=0,phone_cover_rule_count=1,phone_cover_rule_is_managed=False,
                new_root_file_bytes_sampled=False,permissions_changed=False,clock_set=False,verified_clean=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))

