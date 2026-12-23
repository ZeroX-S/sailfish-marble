#!/usr/bin/env python3
"""Replace the v7 recipe in the verified v8 composition without enabling it on the host."""
from combo import RPM,HEADER
from publish import NEVRA,DROP,generate
from exercise import *
import time,json
prior=here.parents[1]/'monitor/session'
checked(prior/'release.py','d5fbd696841c743be6ba0a6a1901ddd342c9458dc691a5e8fd1b8b56685b069e')
checked(prior/'refresh.py','6b90507ce8c8eeef4a15112669ed2dc5e9434176cc2ccce0db13698b1f5549a8')
sys.path.insert(0,str(prior))
import release
OLD='adaptation-marble-init-policy-0.1-1.hadk2.7.aarch64'
OLD_HEADER='1831dc48ca31ec7659437da035d83155692494d1'
OLD_DIGEST='96b157f72d6ff4935ac51241f36ed7be8a82280ceb91ea7396d68c7cde63696b'
LAST='1e31207817db9b08c17152c4e207c426b19057c2a3864ed5bc24a629aa8c4e0c'
FRESH='board/'+NEVRA+'.rpm'
def inputs(d):
    parent=d.parent/'power-session-20261219'
    previous=checked(parent/'joint2/mobile.sha256',LAST)
    rows,parts=release.live_source(parent)
    need(release.manifest(rows)==previous and parts['SHA256SUMS']==previous,'v8')
    before='board/'+OLD+'.rpm'
    need(rows.pop(before)==OLD_DIGEST and sha(parts.pop(before))==OLD_DIGEST,'policy 7')
    rows[FRESH]=RPM
    parts[FRESH]=checked(d/'pack1/policy.rpm',RPM)
    need(checked(d/'pack2/policy.rpm',RPM)==parts[FRESH],'same payload')
    versions=change(parts['board-versions'],OLD.encode(),NEVRA.encode())
    need(versions.decode().splitlines()==sorted(k[6:-4] for k in rows if k.startswith('board/')),'board names')
    parts['board-versions']=versions
    rows['board-versions']=sha(versions)
    parts['SHA256SUMS']=release.manifest(rows)
    need(len(rows)==114 and len([k for k in rows if k.endswith('.rpm')])==96,'inventory')
    return rows,parts
def recipe(d):
    rows,parts=inputs(d)
    generated=generate(d)
    base=d.parent/'power-session-20261219/joint2/run.sh'
    s=checked(base,'9b1fb2bd75d9452caeef3b6ed520a20934d1bfa82ba50396168d24de49b6f110').decode()
    need(s.count(OLD)==2 and s.count(OLD_HEADER)==3,'init package checks')
    s=change(s,LAST,sha(parts['SHA256SUMS'])).replace(OLD,NEVRA).replace(OLD_HEADER,HEADER)
    marker='echo "installed_policy='
    s=change(s,marker,'''(
    cd "$root/usr/libexec/marble-policy-launch"
    echo "'''+sha(generated['launch/launcher.sha256'])+'''  launcher.sha256"|"$bb" sha256sum -s -c -
    "$bb" sha256sum -s -c launcher.sha256
    [ "$(stat -c %u:%g:%a select.sh)" = 0:0:755 ] && [ "$(stat -c %u:%g:%a selected.sh)" = 0:0:644 ] ||exit 72
    [ "$(printf '%s\\n' 'quiet'|awk -f select.awk)" = original ]
    [ "$(printf '%s\\n' 'marble.hardware_policy=1'|awk -f select.awk)" = candidate ]
    if printf '%s\\n' 'marble.hardware_policy=0 marble.hardware_policy=1'|awk -f select.awk >/dev/null;then exit 73;fi
    sh -n select.sh;sh -n selected.sh;sh -n prepare.sh
 )
 echo "'''+sha(generated[DROP])+'''  $root/usr/lib/systemd/system/droid-hal-init.service.d/'''+DROP+'''"|"$bb" sha256sum -s -c -
 [ ! -e /usr/libexec/marble-policy-launch ] && [ ! -e /usr/lib/systemd/system/droid-hal-init.service.d/'''+DROP+''' ] ||exit 75
 echo "launcher_verified=${root##*/}|branch=original|explicit=ok|duplicate=rejected|production_changes=0"
 '''+marker)
    for role in ('upgrade','clean'):
        label='echo "removed=policy|root='+role+'|'
        s=change(s,label,'''[ ! -e "$root/usr/libexec/marble-policy-launch" ] && [ ! -e "$root/usr/lib/systemd/system/droid-hal-init.service.d/'''+DROP+'''" ] ||exit 76
echo "launcher_removed='''+role+'''|paths=0"
'''+label)
    need('--noscripts --notriggers' in s and 'nodeps' not in s and s.count('--root "$root"')==2,'isolated root only')
    for case in (s,s.split("<<'BODY'\n")[1].split('\nBODY\n')[0]):subprocess.run(['sh','-n'],text=True,input=case,check=True)
    return {'run.sh':s.encode(),'mobile.sha256':parts['SHA256SUMS'],'board-versions':parts['board-versions']}
def stream(d,proc,out):
    checked(here.parents[2]/'als/events/joint_policy.py','7dbf82c7a3511124e49b533168125a4735640409982775f6f11ca3bf42897879')
    from joint_policy import Sink
    rows,parts=inputs(d)
    sink=Sink(proc.stdin.fileno())
    source=d.parent/'sensor-events-20261219/integration/mobile.tar'
    with tarfile.open(source,'r:') as src,tarfile.open(mode='w|',fileobj=sink,bufsize=65536,format=tarfile.USTAR_FORMAT) as tar:
        entries={x.name:x for x in src}
        need(len(entries)==len(src.members)==113 and set(rows)-set(parts)<=set(entries),'source count')
        for k in sorted([*rows,'SHA256SUMS']):
            need(not k.startswith('/') and '..' not in Path(k).parts,k)
            item=tarfile.TarInfo(k);item.mode=0o600;item.mtime=1796083200
            if k in parts:
                item.size=len(parts[k]);tar.addfile(item,io.BytesIO(parts[k]))
            else:
                entry=entries[k]
                need(entry.isfile() and 0<entry.size<80*1024*1024,k)
                item.size=entry.size;tar.addfile(item,src.extractfile(entry))
    proc.stdin.close()
    elapsed=time.monotonic()-sink.start
    need(sink.total/elapsed<=sink.cap,'pacing')
    record=dict(bytes=sink.total,elapsed=round(elapsed,2),limit=sink.cap,sha256=sink.hash.hexdigest())
    (out/'sent.json').write_text(json.dumps(record,sort_keys=True)+'\n')
    print(record,flush=True)
def go(d,out,binding):
    payload=recipe(d)
    for k,b in payload.items():need((out/k).read_bytes()==b,k)
    cmd=build.transport(binding)+[shlex.join(['sh','-c',payload['run.sh'].decode()])]
    with (out/'run.log').open('xb') as log,subprocess.Popen(cmd,stdin=subprocess.PIPE,stdout=log,stderr=subprocess.STDOUT,bufsize=0) as proc:
        try:
            stream(d,proc,out)
            result=proc.wait(timeout=252)
        except BrokenPipeError:
            result=proc.wait(timeout=14) or 90
        except BaseException:
            if proc.poll() is None:proc.kill()
            raise
        log.write(f'phone_exit={result}\n'.encode())
        return result
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='init-runtime-20261219' and os.getuid()!=0 and re.fullmatch('joint[0-9]+',sys.argv[3]),'workspace')
    folder=d/sys.argv[3]
    if sys.argv[1]=='--prepare' and len(sys.argv)==4:
        payload=recipe(d);folder.mkdir()
        for k,v in payload.items():
            (folder/k).write_bytes(v)
            print(k,len(v),sha(v))
    elif sys.argv[1]=='--run' and len(sys.argv)==5:
        with Path(build.__file__).open('rb') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            sys.exit(go(d,folder,Path(sys.argv[4])))
    else:raise SystemExit('--prepare DIR jointN, or --run DIR jointN BINDING')
