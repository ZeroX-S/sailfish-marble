#!/usr/bin/env python3
"""Revision eight. Require the original 49-package checks and the exact DSME pair."""
from release import *
from verify import exact,one,BOOT
POST='observer-afterjoint-20261219-123751.log'
POSTHASH='639423c73d2155fe70e91433dfdca927452dcaee3eee8fdf4af966c4d20c540f'
TRIALHASH='9d0c3d5719b59526b5c46998831f5f5a4c8655397b5c3ebab6f78d9117ab027e'
GATE='observer-rejection-20261219-123753.log'
GATEHASH='46e6d1e292d69286896b61c9c1014e8c96e5e480434800641531fbbad81ed999'
LAST='power-after-20261219-123752.log'
LASTHASH='3d79bfc9ccbd358d358a533c59e27d2fc782a5eada46c4625ba87a830df60072'
def live(d):
    old=verified(d/'power-base-20261219-121921.log','3e963c6c1d9289cff8138124e4a2424e721991b3cc97d13ce03736571bd3af97').decode()
    last=verified(d/LAST,LASTHASH).decode()
    def values(txt):
        exact(txt,'boot='+BOOT+'|kernel=7.2.8|os=5.3.0.26','counter=/sys/power/mem_sleep|s2idle [deep]',
             'counter=/sys/power/suspend_stats/success|0','counter=/sys/power/suspend_stats/fail|0',
             'level=s "unknown"','battery_temperature=i -9999','core_temperature=i -9999',
             'estimate_surface_temperature=i -9999','files_verified=5','screen=4|failed=0',
             'barrier=27:5340|end='+BOOT,'swaps=0','counter=/sys/block/zram0/disksize|0')
        need(txt.count('NRestarts=0')==2 and 'module=/usr/lib64/dsme/marble-thermal.so' not in txt and
             'module=/usr/lib64/mce/modules/marble-mempsi.so' not in txt,'production activation')
        need({n for n in re.findall(r'^counter=/sys/power/(\w+)\|absent$',txt,re.M)}=={'autosleep','wake_lock','wake_unlock'},'missing power interfaces')
        probes=re.findall(r'^raw=(cpu\d[\w-]+)\|mC=(\d+)$',txt,re.M)
        need(len(probes)==len(set(n for n,v in probes))==13,'sensor samples')
        total=int(one(txt,r'^MemTotal:\s+(\d+) kB$'))
        free=int(one(txt,r'^MemAvailable:\s+(\d+) kB$'))
        need(0<free<=total and 'oom_kill 0' in txt,'memory')
        return dict(battery_dC=int(one(txt,r'^battery_dC=(\d+)$')),peak_mC=max(int(v) for n,v in probes),available_KiB=free,
                    psi_stall_total_us=int(one(txt,r'^some avg10=.+ total=(\d+)$')))
    for label,count in [('process=',6),('installed=',5),('module=',45)]:
        a,b=[[x for x in t.splitlines() if x.startswith(label)] for t in (old,last)]
        need(a==b and len(a)==count,label)
    return [values(old),values(last)]
def check_thermal(text):
    need(text.count('dsme_profile=')==2,'profiles')
    for role in ('upgrade','clean'):
        marker=f'dsme_profile={role}|observer=1.hadk2.8|time_source=marble-iphb|services_started=0'
        exact(text,marker)
        segment=text.split(marker,1)[1].split('installed_policy='+role,1)[0]
        exact(segment,'usr/lib64/dsme/marble-thermal.so: OK','usr/lib64/dsme/marble-iphb.so: OK','etc/dsme/modules.conf: OK')
def audit(d):
    raw=json.loads(verified(d/'verified.json','447cb8e8f6e0d8a33cb93da07705905c97db77eb4c552b693d4b4ed0526d461b'))
    folder=d/'joint1'
    for name,blob in recipe(d).items():need((folder/name).read_bytes()==blob,name)
    rows,parts=supply(d)
    verified(d/'absent',rows['absent'])
    sent=json.loads((folder/'sent.json').read_text())
    need(sent['bytes']==150097920 and sent['limit']==1048576 and 150<sent['elapsed']<218 and
         sent['bytes']/sent['elapsed']<=sent['limit'] and
         sent['sha256']=='9f46b9f9f0b39d674cacc1b725232a8dc84820a8381fc2ba5cb2d184ae23a003','stream')
    log=verified(folder/'run.log',TRIALHASH).decode()
    check_thermal(log)
    count=0
    for tok in ('dsme_profile=clean','dsme_profile=upgrade','services_started=0','1.hadk2.8',
                'usr/lib64/dsme/marble-thermal.so: OK','usr/lib64/dsme/marble-iphb.so: OK','etc/dsme/modules.conf: OK'):
        need(tok in log,tok)
        try:check_thermal(log.replace(tok,'[absent]',1))
        except ValueError:count+=1
        else:raise ValueError('false positive '+tok)
    before=verified(d/'observer-prejoint-20261219-123323.log','99b217f70fe6f816b52a9cb383cc119cbd00f532d67d5321a63dfc44007683d6').decode()
    post=verified(d/POST,POSTHASH).decode()
    for t in (before,post):
        exact(t,'observer_paths=0','observer_mounts=0','failed=0',
             '53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225  /usr/lib64/dsme/marble-thermal.so',
             '18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691  /etc/dsme/modules.conf')
    comparison=json.loads(subprocess.check_output([sys.executable,'-B',str(here/'compare.py'),str(d),POST],timeout=15))
    need(comparison['assembly']['packages']==49 and comparison['assembly']['restored']==[795,754],'assembly')
    gate=verified(d/GATE,GATEHASH).decode()
    exact(gate,'observer_active=no|reason=kernel-or-rpm-mismatch',
          'boot='+BOOT+'|kernel=7.2.8|observer=adaptation-marble-dsme-temperature-0.1-1.aarch64|10e017bcaa57913de104a7eafcd8c84771331eb8')
    return dict(boot=BOOT,revision=8,stream=sent,assembly=comparison['assembly'],post=comparison['post'],
          negative_receipts=comparison['test_cases']+count,payload=raw['hadk2_rpm'],live=live(d),
          production_kernel='7.2.8',production_observer_loaded=False,temperature_real_on_bus=False,
          real_boot=False,physical_rollback=False,release_accepted=False)
if __name__=='__main__':
    print(json.dumps(audit(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
