#!/usr/bin/env python3
"""No service operations. Reproduce six real drop-ins plus the new launcher."""
from exercise import *
from combo import RPM
import json,time
UNIT='droid-hal-init.service'
def meta(d):
    src=checked(d/'launch-unit-20261219-131128.log','119a5d0b21caf8addaba86ecd281cddffa3b538a2ea41ee93c1055656a820e08')
    entries=re.findall(r'^(\w{64})  (/\S+)$',src.decode(),re.M)
    need(len(entries)==7 and entries[0][1]=='/usr/lib/systemd/system/'+UNIT,'base')
    return entries
def extract(d):
    content=meta(d)
    out=d/'unit-input';out.mkdir()
    table=checked(d/'joint1/mobile.sha256','9af994b297531f259e472865682ad9d4a166e95656868a23e53b0f7e1922dabf')
    sums={k:h for h,k in (line.split() for line in table.decode().splitlines())}
    packages=['base/droid-config-halium-marble-','board/adaptation-marble-halium-hwc2-session-',
              'board/adaptation-marble-halium-sensors-','board/adaptation-marble-halium-audio-',
              'board/adaptation-marble-halium-official-std-','board/adaptation-marble-startup-readiness-']
    result={}
    with tarfile.open(d.parent/'sensor-events-20261219/integration/mobile.tar','r:') as arc:
        for (h,name),prefix in zip(content[1:],packages):
            names=[n for n in sums if n.startswith(prefix)]
            need(len(names)==1,prefix)
            key=names[0];blob=arc.extractfile(key).read()
            need(sha(blob)==sums[key],key)
            b=subprocess.run(['tar','-xOf','-','.'+name],input=blob,capture_output=True,check=True,timeout=8).stdout
            need(sha(b)==h,name)
            (out/Path(name).name).write_bytes(b)
            result[name]=dict(source=key,digest=h,package_digest=sha(blob))
            time.sleep(.35)
    (d/'unit-input.json').write_text(json.dumps(result,sort_keys=True,indent=2)+'\n')
def material(d):
    table=meta(d)
    payload={'unit.sh':(here/'unit.sh').read_bytes(),'private.sh':(here/'private.sh').read_bytes()}
    payload['policy.rpm']=checked(d/'pack1/policy.rpm',RPM)
    config=json.loads(checked(d/'systemd.json','560a8ad9dee8bbfee82b16fa9b9fb6bf98faffb934bd7da5bc4cca6cb4f377f7'))
    rpm=d/'headers'/config['systemd-analyze']['file']
    payload['analyze.rpm']=checked(rpm,'d2c37a0eadae8ee4f362e1eae23fd348fc226c3db4ad74b697da8b2d666b5983')
    for h,k in table[1:]:
        payload['units/'+Path(k).name]=checked(d/'unit-input'/Path(k).name,h)
    payload['hardware.sha256']=''.join(h+'  '+k+'\n' for h,k in table).encode()
    payload['SHA256SUMS']=manifest(payload)
    s=change((here/'unit-run.sh').read_text(),'PIN  SHA256SUMS',sha(payload['SHA256SUMS'])+'  SHA256SUMS')
    for item in [s.encode(),payload['unit.sh'],payload['private.sh']]:subprocess.run(['sh','-n'],input=item,check=True)
    return s,payload
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='init-runtime-20261219' and os.getuid()!=0,'workspace')
    if sys.argv[1]=='--extract':
        extract(d)
        sys.exit()
    need(len(sys.argv)==5 and sys.argv[1]=='--verify-only' and re.fullmatch('unit[0-9]+',sys.argv[3]),'--verify-only DIR unitN binding')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        stage=d/sys.argv[3];stage.mkdir()
        cmd,parts=material(d);items={}
        (stage/'envelope.sh').write_text(cmd)
        for k,b in parts.items():
            path=stage/k;path.parent.mkdir(exist_ok=True);path.write_bytes(b);items[k]=path
        ssh=build.transport(Path(sys.argv[4]))+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','3','50','taskset','-c','0','nice','-n','19','sh','-c',cmd])]
        result=build.send_paced(ssh,items,stage)
        log=(result.stdout+result.stderr).decode(errors='replace')+f'phone_exit={result.returncode}\n'
        (stage/'run.log').write_text(log)
        print(log[-2440:])
        sys.exit(result.returncode)
