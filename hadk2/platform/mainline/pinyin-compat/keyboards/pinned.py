"""Keep the earlier build provenance separate from the later RPM trials."""
from pathlib import Path
import json,os
from generate import need
BOOT='361a4524-f25c-4ebe-bd66-08807873c80c'
def transport(d):
    f=d.parent/'boot-recheck-20261220/phone-binding.json'
    need(f.resolve()==f and not f.stat().st_mode&0o077 and f.stat().st_uid==os.getuid(),'private binding')
    now=json.loads(f.read_bytes())
    prev=json.loads((d/'phone-binding.json').read_bytes())
    need(now==dict(prev,boot_id=BOOT) and now['peer']=='192.168.3.103','phone binding changed')
    return ['ssh','-T','-i',now['key'],'-o','IdentitiesOnly=yes','-o','BatchMode=yes',
        '-o','StrictHostKeyChecking=yes','-o','UserKnownHostsFile='+now['known_hosts'],
        '-o','ConnectTimeout=6','-o','ServerAliveInterval=6','-o','ServerAliveCountMax=2','root@'+now['peer']]
