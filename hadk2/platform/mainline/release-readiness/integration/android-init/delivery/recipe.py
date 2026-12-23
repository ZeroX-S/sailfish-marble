#!/usr/bin/env python3
"""Compile line selectors for the captured v3 rules. Never package donor rc files."""
from pathlib import Path
import fcntl, os, re, subprocess, sys
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/'handoff'))
from radio_policy import transform, inputs, BOOT, need, sha, POST
from plan import old, CONF, PREFIX, BASE, CODEC_PIN
LIGHT=HERE.parents[2]/'als/events'
sys.path.insert(0,str(LIGHT))
NAME='adaptation-marble-init-policy'
NEVRA=NAME+'-0.1-1.hadk2.7.aarch64'
SENSOR='vendor/etc/init/vendor.sensors.sscrpcd.rc'
RAW_SENSOR='229f1998520806f079318a0053ee125f24c23746ad0704e2dfd525f59b62d701'
NS='/usr/share/marble-init-policy'
BIN='usr/libexec/marble-official/'
PIN={
 'usr/share/marble-halium/android.conf': PREFIX,
 'etc/marble-halium/codec2-software/android.conf': CODEC_PIN,
 BIN+'start-android':'30ff02640337c586b8f3d1e39485afe25a12f42b86e68fcd5399e86eef4d9409',
 BIN+'busybox':'a7e1beb47cd4a6775204ef710b8241d7793d91f38c0f96656c04b2f3df4e9d26',
 BIN+'marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh':'23de31af51fbcde549e067819afb292ad8c991b71e566fc4a763101c9812372e',
 'usr/libexec/marble-startup/prepare-graphics.sh':'0b1fb3e1cb0db2694bdf13facd16217f1922bd10a107303c234e3d9738c7df10',
 'etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf':'9e26bbaf7893c2f5018aca073aa2d0279f6f65bf0f9c05e5a3705e38f6cfad3a',
 'run/marble-halium-sensors/sscrpcd.rc':'ef67b8beaadcbd81580803df8aedb425d2b9529bacf7bb3734f279dd86dfee42'}
INV='policy-inventory-20261219-091156.log'
HOST='delivery-host-20261219-091336.log'
def checked(f,pin):
    b=f.read_bytes()
    need(not f.is_symlink() and sha(b)==pin,f)
    return b
def manifest(rows):
    return ''.join(f'{h}  {k}\n' for k,h in sorted(rows.items())).encode()
def digests(files):
    return manifest({k:sha(b) for k,b in files.items()})
def edits(before,after):
    # Reuse an existing line whenever possible, including moved declarations.
    # Each new literal must be one of the authored changes.
    lines=before.decode().splitlines()
    rows=[];prior=0;copy_start=0
    for row in after.decode().splitlines():
        if prior<len(lines) and lines[prior]==row:
            idx=prior+1
        elif row in lines:
            idx=lines.index(row)+1
        else:
            need(not row or row.lstrip().startswith(('# ','onrestart restart ','interface android.hardware.health@')) or
                 row in ('    class hal','    oneshot','    disabled'),row)
            rows.append('add:'+row)
            prior=0;continue
        if prior and idx==prior+1:
            rows.pop()
        else:
            copy_start=idx
        rows.append(f'copy {copy_start} {idx}')
        prior=idx
    output=[]
    for op in rows:
        if op.startswith('add:'):output.append(op[4:])
        else:
            _,a,b=op.split()
            output+=lines[int(a)-1:int(b)]
    need(('\n'.join(output)+'\n').encode()==after,'edit roundtrip')
    return ('\n'.join(rows)+'\n').encode()
def material(d):
    inv=checked(d/INV,'4eab15f5eba734eed64b8bce070b179ba41286d22f2cfb82d76d729a0816cad2').decode()
    captured=checked(d/HOST,'03a48afd38ffde26778bc665c8b38afa2159fe1122397ac70e30e79b40500161').decode()
    for log in (inv,captured):
        need(log.startswith('boot='+BOOT+'|lxc=1445') and log.endswith('end='+BOOT+'|lxc=1445\n'),'inventory boot')
    need('package '+NAME+' is not installed' in inv and 'NRestarts=0' in inv,'policy already installed')
    source=d.parent/'init-handoff-20261219'
    orig,new,info=transform(source)
    data,proof=inputs(source)
    need(len(orig)==217 and len(new)==41 and proof['activated'] is False and info['version']==3,'v3 only')
    for name,blob in data.items():need((source/'radio-candidate'/name).read_bytes()==blob,name)
    def host(k):return 'system/'+k if k.startswith('system_ext/') else k
    actual={f:h for h,f in re.findall(r'^([a-f0-9]{64})  (\S+)$',captured,re.M)}
    expect={host(k):sha(v) for k,v in orig.items()}
    need({k for k,h in expect.items() if actual.get(k)!=h}=={SENSOR},'only sensor input rebound')
    need(expect[SENSOR]==PIN['run/marble-halium-sensors/sscrpcd.rc'] and SENSOR not in new,'sensor conflict')
    expect[SENSOR]=RAW_SENSOR
    need(actual==expect,'unexpected host input')
    modes=dict(re.findall(r'^src=([^|]+)\|([0-9:]+)$',captured,re.M))
    need(len(modes)==217 and modes.keys()==actual.keys(),'mode inventory')
    def attrs(k,size):
        return {'init.environ.rc':'0:2000:750',POST:'0:2000:755'}.get(k,'0:0:644')+':'+str(size)
    for k,v in orig.items():need(modes[host(k)]==attrs(k,1922 if k==SENSOR else len(v)),k)
    def metadata(values):return ''.join(sorted(f'{k}|{v}\n' for k,v in values.items())).encode()
    cd=d.parent/'android-init-20261219'
    runtime=old(cd)[1][CONF]
    need(sha(runtime)==BASE and sha(runtime[:2843])==PREFIX,'assembled source')
    launcher=checked(cd/'start-android',PIN[BIN+'start-android']).decode()
    cursor=0
    for token in ('cp /usr/share/marble-halium/android.conf "$config"','lxc.include = ','for name in kernel/','for node in binder','lxc-start -n android'):
        need(launcher.count(token)==1,token)
        cursor=launcher.index(token,cursor)+len(token)
    for n,key in enumerate(('binder','hwbinder','vndbinder'),1):
        rule=f' = c 505:{n} rwm\n'.encode()
        need(runtime.count(rule)==2,key)
        runtime=runtime.replace(rule,f' = c {key} rwm\n'.encode())
    result={'host.sha256':manifest(actual),'modes':metadata(modes),'base.digest':(sha(runtime)+'\n').encode(),
        'board.sha256':manifest(PIN),'output-modes':metadata({k:attrs(k,len(v)) for k,v in new.items()}),
        **{k:data[k] for k in ('candidate.sha256','scope.conf')},
        **{f:(HERE/f).read_bytes() for f in ('stage.sh','edits.awk','binder.awk')}}
    for k,v in new.items():
        need(re.fullmatch(r'[a-zA-Z0-9_@/.-]+',k) and '..' not in k and not k.startswith('/'),k)
        result['edits/'+k+'.lines']=edits(orig[k],v)
    result['SHA256SUMS']=digests(result)
    return result
def tools(d):
    saved=d.parent/'sensor-events-20261219/build16'
    params=checked(saved/'inputs.sha256','b36ae39f37ff17132304ff304b532e6f3987fddace839df2ddf52f108600a4c0')
    files={}
    for ln in params.decode().splitlines():
        h,f=ln.split()
        if f.startswith('tools/'):
            src=d.parent/'usb-supply-20261219'/f
            checked(src,h);files[f]=src
    need(len(files)==5,'5 RPM build inputs')
    return files
def runner():
    checked(LIGHT/'build.py','0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545')
    import build
    build.names=['policy.rpm']
    ext,body=build.scripts()
    for s in ('taskset -c 0 nice -n 19','marble-alscc.','MANIFEST_PIN','for file in policy.rpm;do'):
        need(s in ext,s)
    need('cp "$t/build/policy.rpm" .' in body and 'capsh --drop=all' in body,'isolator')
    body=body.replace('size=448m','size=48m')
    return build,ext,body
def package(d,dest,binding):
    values=material(d)
    files=tools(d)
    build,ext,body=runner()
    cmd=build.transport(binding)
    dest.mkdir()
    for k,b in values.items():
        f=dest/'policy'/k;f.parent.mkdir(exist_ok=True,parents=True)
        f.write_bytes(b);files['source/policy/'+k]=f
    files['source/init-policy.spec']=HERE/'init-policy.spec'
    build.submit(cmd,dest,files,ext,body,HERE/'pack.sh')
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='init-delivery-20261219' and os.getuid()!=0,'evidence folder')
    if sys.argv[1:] == ['--check',sys.argv[2]]:
        payload=material(d)
        for k in ['stage.sh','pack.sh']:subprocess.run(['sh','-n',HERE/k],check=True,timeout=4)
        runner()
        print('policy=ready|files=%d|bytes=%d|metadata=%s'%(len(payload),sum(map(len,payload.values())),sha(digests(payload))))
    else:
        need(len(sys.argv)==5 and sys.argv[1]=='--package' and re.fullmatch('build[0-9]+',sys.argv[3]),'--package DIR buildN BINDING')
        with (LIGHT/'build.py').open('rb') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            package(d,d/sys.argv[3],Path(sys.argv[4]))
