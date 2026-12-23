"""Check all header identities and the two repeated direct policy transitions."""
from transaction import OLD,NEW,need,sha
import re
def inspect(log,data):
    steps=['new','previous','upgrade','rollback','final']
    found=re.findall(r'^switch=([a-z]+)\|entries=(\d+)\|all=([0-9a-f]{64})\|policy=([0-9a-f]{40})\|paths=(\d+)\|verify=10\|config_leftovers=0$',log,re.M)
    need([x[0] for x in found]==steps,'upgrade order')
    phases=[]
    for i,(name,n,h,header,k) in enumerate(found):
        table='nine' if i%2 else 'installed'
        need(n=='797' and k=='70' and header==(OLD if i%2 else NEW),'rpm transition')
        need(h==sha(data[table+'.tsv']) and len(data[table+'.digests'].splitlines())==70,'state '+table)
        phases.append(int(9 if i%2 else 10))
    text=log.split('tree=initial|')[1].split('direct_downgrade=')[0]
    need('package_transition=10,9,10,9,10|normal_triggers=1|script_bypass=0|candidate_boot=0' in text,'hooks')
    need('error:' not in text and 'failed' not in text.lower(),'upgrade error')
    return dict(versions=phases,headers_per_step=797,checked_files_per_step=70,rpm_verify_per_step=10,
                triggers_enabled=True,development_signatures=False,physical=False)
def transitions(log,data):
    res=inspect(log,data)
    keys=['switch=new','switch=previous','switch=upgrade','switch=rollback','switch=final',
        'normal_triggers=1','script_bypass=0','paths=70|verify=10',OLD,NEW,'config_leftovers=0']
    for token in keys:
        need(token in log,token)
        try:inspect(log.replace(token,'bad',1),data)
        except (ValueError,IndexError):continue
        raise ValueError('corrupted transition '+token)
    res.update(rejected=len(keys))
    return res
