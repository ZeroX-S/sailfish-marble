#!/usr/bin/env python3
"""Generate a guarded launcher from the measured board RPM input."""
from exercise import *
import json,difflib
TEMPLATE='30ff02640337c586b8f3d1e39485afe25a12f42b86e68fcd5399e86eef4d9409'
ORIGINAL='2affde9924f8a00d019c56bb849d8c802fab79c5556d06d790cd67027c8313ef'
DROP='zzz-marble-hardware-policy.conf'
POLICY='adaptation-marble-init-policy'
NEVRA=POLICY+'-0.1-1.hadk2.9.aarch64'
def launcher(d):
    raw=old(d)['parts/usr/libexec/marble-official/start-android']
    need(checked(d.parent/'android-init-20261219/start-android',TEMPLATE)==raw,'base launcher')
    s=raw.decode()
    anchor='lxc-start -n android -f "$config" -F -l INFO -o "$stage/lxc.log" &\nlauncher=$!\n\n'
    s=change(s,anchor,'''launcher=
published=0
policy=/usr/libexec/marble-policy-launch/prepare.sh

''')
    s=change(s,'    if kill -0 "$launcher" 2>/dev/null; then','''    trap - EXIT HUP INT TERM
    if [ -n "$launcher" ] && kill -0 "$launcher" 2>/dev/null; then''')
    s=change(s,'    while read -r name value; do','''    if [ "$published" = 1 ]; then
        /bin/sh "$policy" --withdraw || result=1
    fi
    while read -r name value; do''')
    s=change(s,'lxc-wait -n android -s RUNNING -t 15', '''# No fallback after a requested staging failure. The stop handler
# and captured sysctl restoration still belong to this one launcher.
/bin/sh "$policy" --stage || fail policy-preparation
published=1
config=$stage/hardware-policy/android.conf
[ -f "$config" ] && [ ! -L "$config" ] ||fail unpublished
printf 'marble_policy=selected|mounts=41|state=pre-launch\\\\n'
'''.replace('\\\\n','\\n')+anchor+'lxc-wait -n android -s RUNNING -t 15')
    # "Ready" is the transport notification. Do not turn boot acceptance
    # into a precondition for starting the providers outside this container.
    need(s.count('lxc-start ')==1 and s.count('systemd-notify --pid=')==1 and
        s.count('lxc-stop ')==2 and s.index('for node in binder')<s.index('trap cleanup EXIT')<
        s.index('--stage ||')<s.index('lxc-start ')<s.index('lxc-wait '),'order')
    need(s.count('marble_halium_lxc=ready|gate=property-service')==1,'readiness')
    diff=''.join(difflib.unified_diff(raw.decode().splitlines(True),s.splitlines(True),'a/start-android','b/start-android'))
    return s.encode(),diff
def generate(d):
    prefix=d.parent/'init-delivery-20261219/build1/policy'
    sums=checked(prefix/'SHA256SUMS',ORIGINAL)
    payload={k:checked(prefix/k,h) for h,k in (row.split() for row in sums.decode().splitlines())}
    need(len(payload)==51 and manifest(payload)==sums,'policy bytes')
    payload['SHA256SUMS']=sums
    launch={k:(here/k).read_bytes() for k in ('select.sh','select.awk','prepare.sh')}
    launch['selected.sh'],patch=launcher(d)
    need(patch==(here/'0001-prepare-before-lxc.patch').read_text(),'handoff patch')
    for k,v in launch.items():
        if k.endswith('.sh'):subprocess.run(['sh','-n'],input=v,check=True)
    launch['launcher.sha256']=manifest(launch)
    return {**{'policy/'+k:v for k,v in payload.items()},**{'launch/'+k:v for k,v in launch.items()},
            'launch.spec':(here/'launch.spec').read_bytes(),DROP:(here/DROP).read_bytes()}
def helpers(d):
    build.names=['policy.rpm']
    need(build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','helper')
    ext,body=build.scripts()
    body=body.replace('size=448m','size=48m')
    prev=d.parent/'sensor-events-20261219/build16/inputs.sha256'
    tools={}
    for line in checked(prev,'b36ae39f37ff17132304ff304b532e6f3987fddace839df2ddf52f108600a4c0').decode().splitlines():
        h,k=line.split()
        if k.startswith('tools/'):
            p=d.parent/'usb-supply-20261219'/k
            checked(p,h);tools[k]=p
    need(len(tools)==5,'tools')
    return tools,ext,body
def pack(d,out,binding):
    with Path(build.__file__).open('rb') as f:
        fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
        items,ext,inner=helpers(d)
        payload=generate(d);out.mkdir()
        for name,v in payload.items():
            p=out/name;p.parent.mkdir(parents=True,exist_ok=True)
            p.write_bytes(v);items['source/'+name]=p
        build.submit(build.transport(binding),out,items,ext,inner,here/'pack.sh')
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='init-runtime-20261219' and os.getuid()!=0,'workspace')
    if sys.argv[1]=='--diff':print(launcher(d)[1],end='')
    elif sys.argv[1]=='--check':print(json.dumps({k:sha(v) for k,v in generate(d).items()},sort_keys=True,indent=2))
    else:
        need(len(sys.argv)==5 and sys.argv[1]=='--package' and re.fullmatch('pack[0-9]+',sys.argv[3]),'--package DIR packN binding')
        pack(d,d/sys.argv[3],Path(sys.argv[4]))
