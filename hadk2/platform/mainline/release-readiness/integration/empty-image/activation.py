"""Generate an identity-only reader for the candidate, and compare its two
window boundaries. No commands on the phone, slot client or automatic login.
"""
import uuid
from storage import *
from runtime import evaluate as previous_gate
from runtime import identity as canonical
def installed(d):
    _,meta=derived(d)
    need(meta==json.loads((d/'storage.json').read_text()),'source')
    base=json.loads((directory(d)/'manifest.json').read_text())['root_files']
    fields=dict(meta['after'])
    # The startup scripts legitimately change the 13 known files. Credentials,
    # current service state, audio and hardware clients must not be touched.
    for p,s in base.items():
        if p in (HOLD, '/etc/fstab','/etc/marble-trial9'):continue
        if p in fields:
            need(s['digest']==meta['before'][p]['sha256'],p)
            continue
        fields[p]=dict(sha256=s['digest'],mode=s['mode'][2:],bytes=s['size'])
    need(len(fields)>86 and sum(p.endswith('.ko') and '/marble-native-aw88263s/' in p for p in fields)==6,'integrity list')
    return fields
def rows(table):
    return ''.join(v['sha256']+'  '+p+'\n' for p,v in sorted(table.items()))
def generate(d):
    table=installed(d)
    base=(here.parent/'trial/witness.sh').read_text()
    output=edit(base,'echo "time=$(cut', '''[ "$(cat /run/marble-trial/storage-boot)" = "$b" ] && [ "$(stat -c %u:%g:%a:%h /run/marble-trial/storage-boot)" = 0:0:600:1 ]
# Exact mount layout, live boot, hardware and read-only block checks must all pass.
echo "'''+table[ASSERT]['sha256']+'  '+ASSERT+'\n'+table[MOUNTS]['sha256']+'  '+MOUNTS+'''"|sha256sum -c - >/dev/null
/usr/libexec/marble-official/assert-lv / root
/usr/libexec/marble-official/assert-lv /home home
echo "trial_storage=$b|selected=1|legacy_ready=0|owned_by_trial=1"
while read -r expected path;do
 [ -f "$path" ] && [ ! -L "$path" ] && [ "$(readlink -f "$path")" = "$path" ]
 [ "$(stat -c %u:%g:%h "$path")" = 0:0:1 ]
 sum=$(sha256sum "$path")
 [ "${sum%% *}" = "$expected" ]
 echo "artifact=$path|digest=$expected|size_mode=$(stat -c %s:%a "$path")"
done <<'EXPECTED_FILES'
'''+rows(table)+'''EXPECTED_FILES
echo "time=$(cut''')
    subprocess.run(['sh','-n'],input=output.encode(),timeout=3,check=True)
    return output

def extract(table,txt):
    lines=txt.splitlines()
    need(len(lines)>len(table)+5,'truncated or current OS')
    first=lines[0].split('|')[0]
    need(first.startswith('boot='),'anonymous')
    boot=canonical(first[5:])
    start=len(lines)-len(table)-3
    block=['trial_storage='+boot+'|selected=1|legacy_ready=0|owned_by_trial=1']
    block.extend('artifact='+p+'|digest='+v['sha256']+'|size_mode='+str(v['bytes'])+':'+v['mode'] for p,v in sorted(table.items()))
    need(lines[start:-2]==block and lines[-2].startswith('time=') and lines[-1]=='end='+boot,'late integrity or identity')
    need(not any(x.startswith(('artifact=','trial_storage=')) for x in lines[:start]),'duplicate')
    return '\n'.join(lines[:start]+lines[-2:])+'\n'

def evaluate(d,folder,previous):
    table=installed(d)
    items={}
    for name in ('before','after','progress','renderer','early'):
        p=folder/(name+'.log')
        need(p.is_file() and not p.is_symlink() and p.stat().st_size<54000,name)
        txt=p.read_text()
        items[name]=extract(table,txt) if name in ('before','after') else txt
    result=previous_gate(directory(d),items,previous)
    result.update(trial_files_verified=len(table),verified_twice=True,system_approved=False)
    return result

def test(d):
    table=installed(d)
    text=generate(d)
    manifest=rows(table)
    need(text.count(manifest)==1 and '--getro' in text,'expected input')
    original=checked(directory(d)/'runtime-20261219-154755.log','03186c0009378ccee7ebaf9a05167e152f52a41e8e255472d9e20e5af2595e27').decode()
    try:extract(table,original)
    except ValueError:pass
    else:raise ValueError('original OS accepted')
    # Exercise the added integrity fields only. Existing full parser tests
    # exercise the timing, package, Android and early-log requirements.
    b='00000000-0000-4000-b000-000000000090'
    prefix=['boot='+b,'shape','fixture']
    block=['trial_storage='+b+'|selected=1|legacy_ready=0|owned_by_trial=1']
    block.extend(f"artifact={p}|digest={v['sha256']}|size_mode={v['bytes']}:{v['mode']}" for p,v in sorted(table.items()))
    suffix=['time=201.25','end='+b]
    sample=prefix+block+suffix
    need(extract(table,'\n'.join(sample))=='\n'.join(prefix+suffix)+'\n','extension')
    rejected=0
    for i in range(len(prefix),len(prefix)+len(block)):
        for altered in [sample[:i]+sample[i+1:],sample[:i]+[sample[i]+'x']+sample[i+1:]]:
            try:extract(table,'\n'.join(altered))
            except ValueError:rejected+=1
            else:raise ValueError('unverified input')
    need((d/'trial-witness.sh').read_text()==text,'generated reader')
    return dict(trial_files=len(table),script_sha=sha(text.encode()),input_sha=sha(manifest.encode()),
                missing_or_wrong=rejected,old_os_rejected=True,synthetic=True,hardware_checked=False)
if __name__=='__main__':
    d=Path(sys.argv[2]).absolute()
    if sys.argv[1]=='--emit':print(generate(d),end='')
    elif sys.argv[1]=='--check':print(json.dumps(test(d),sort_keys=True,indent=2))
    elif sys.argv[1]=='--read' and len(sys.argv)==5:
        result=evaluate(d,Path(sys.argv[3]).absolute(),sys.argv[4])
        print(json.dumps(result,indent=2,sort_keys=True))
        sys.exit(0 if result['trial_checks_passed'] else 1)
    else:sys.exit('--emit DIR | --check DIR | --read DIR LOGDIR PREVIOUS_BOOT')
