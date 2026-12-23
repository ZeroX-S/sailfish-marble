#!/usr/bin/env python3
"""A derivative of the audited v9 engineering launcher, with no embedded donor files."""
from runner import src, sha, checked, need, change, manifest, build
from publish import generate as original, helpers, ORIGINAL, DROP
from pathlib import Path
import os,sys,subprocess,fcntl,re,json
HEALTH='vendor/etc/init/android.hardware.health@2.1-service.rc'
OLD='183f34902ec6d14ada70658e4e883663d05146a000b97ceb3b8e3cc19b2cddec'
INPUT='796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08'
OUTPUT='51581aff72a238e9daee47d03c98910c92b16ba5e10f7fbc18fcafe581a15175'
LINK='    symlink /sys/class/power_supply/qcom-battmgr-bat/capacity /dev/marble-health-qcom-battmgr-capacity'
ADDED='on early-init\n'+LINK+'\n\n'
NEVRA='adaptation-marble-init-policy-0.1-1.hadk2.10.aarch64'

def render(d):
    old=d.parent/'init-runtime-20261219'
    body=original(old)
    need({k:sha(v) for k,v in body.items()}==json.loads((old/'inputs.json').read_text()),'unmodified v9 baseline')
    lines='policy/edits/'+HEALTH+'.lines'
    prior=checked(src.parent/'handoff/health-private.rc',OLD)
    rule=ADDED.encode()+prior
    body[lines]=(''.join('add:'+line+'\n' for line in ADDED.splitlines())).encode()+body[lines]
    def edit(name,a,b):body[name]=change(body[name].decode(),a,b).encode()
    edit('policy/candidate.sha256',OLD+'  '+HEALTH,sha(rule)+'  '+HEALTH)
    edit('policy/output-modes',HEALTH+'|0:0:644:'+str(len(prior)),HEALTH+'|0:0:644:'+str(len(rule)))
    body['policy/SHA256SUMS']=manifest({k[7:]:v for k,v in body.items() if k.startswith('policy/') and k!='policy/SHA256SUMS'})
    key='launch/prepare.sh'
    edit(key,ORIGINAL,sha(body['policy/SHA256SUMS']))
    edit(key,'verify_result(){',(src/'capacity.inc').read_text()+'\nverify_result(){')
    edit(key,'type f|wc -l)" = 42','type f|wc -l)" = 43')
    edit(key,'        cat "$stage/android.conf" "$pkg/scope.conf"|cmp - android.conf ||exit 1',
       '''        capacity_file health-capacity.so ||exit 1
        { cat "$stage/android.conf" "$pkg/scope.conf" && printf '%s\\n' "$mount_line"; } |cmp - android.conf ||exit 1''')
    edit(key,'owned=42','owned=43')
    edit(key,'work=$(mktemp', '''check_args "$prefix/proc/cmdline" ||fail sku
check_source ||fail health-input
work=$(mktemp''')
    edit(key,'verify_result "$sandbox/hardware-policy" ||fail mismatch','''make_capacity "$sandbox/hardware-policy" ||fail capacity
check_source ||fail health-drift
verify_result "$sandbox/hardware-policy" ||fail mismatch''')
    edit(key,'inputs=217|mounts=41','inputs=217|mounts=42')
    edit('launch/selected.sh','selected|mounts=41','selected|mounts=42')
    body['launch/launcher.sha256']=manifest({k[7:]:v for k,v in body.items() if k.startswith('launch/') and k!='launch/launcher.sha256'})
    edit('launch.spec','Release: 1.hadk2.9','Release: 1.hadk2.10')
    edit('launch.spec','to the hardware container.','to the hardware container. The matching Health library is adapted in\\nRAM to read the existing QCOM capacity attribute via Android /dev.')
    for name,b in body.items():
        need(not name.endswith('.so') and b'\x7fELF' not in b and b'\0' not in b,'no donor')
        if name.endswith('.sh'):subprocess.run(['sh','-n'],input=b,check=True,timeout=3)
    need(len(body)==59,'file count')
    return body,rule

def package(d,folder,binding):
    need(re.fullmatch('pack[0-9]+',folder) and os.getuid()!=0 and d.name=='halium-loops-20261219','path')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        items,ext,body=helpers(d)
        payload,rule=render(d)
        out=d/folder;out.mkdir()
        for k,b in payload.items():
            p=out/k;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b);items['source/'+k]=p
        recipe=out/'package.sh'
        recipe.write_text(change((src.parent/'harness/pack.sh').read_text(),'hadk2.9','hadk2.10'))
        build.submit(build.transport(binding),out,items,ext,body,recipe)
if __name__=='__main__':
    os.umask(0o077)
    root=Path(sys.argv[1]).resolve()
    if len(sys.argv)==2:
        data,rc=render(root)
        print(json.dumps(dict(files={k:sha(v) for k,v in data.items()},health=sha(rc),nevra=NEVRA),indent=2,sort_keys=True))
    else:
        need(len(sys.argv)==5 and sys.argv[2]=='--package','arguments')
        package(root,sys.argv[3],Path(sys.argv[4]))
