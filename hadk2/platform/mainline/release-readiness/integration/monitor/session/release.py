#!/usr/bin/env python3
"""Revision 8, replace exactly one board package. Keep the same isolated test boundaries."""
from trial import *
from paired import NEXT_RPM
from pack import OLD, IPHB, NEW
from sustain import change
from refresh import live_source,refreshed
import json,time
OLD_LIST='1e9629c59ad844a8b7992b8cfcbd6542c1f968abb2133c9088ef4fe08be5bf27'
PREVIOUS='976acaa39a938460171bb8523016e9a5fedb63adca39003d3f8c5d690709f08b'
PRIOR='board/adaptation-marble-dsme-temperature-0.1-1.hadk2.4.aarch64.rpm'
REVISED=PRIOR.replace('hadk2.4','hadk2.8')
VER='5040bcc38bedcb43051a0578e2409c936abe5562'
DELIVERY=here.parents[1]/'android-init/delivery'
def manifest(rows):
    return ''.join(v+'  '+k+'\n' for k,v in sorted(rows.items())).encode()
def metadata(d):
    parent=d.parent/'init-delivery-20261219/joint1'
    files=verified(parent/'mobile.sha256',OLD_LIST)
    rows={row[66:]:row[:64] for row in files.decode().splitlines()}
    need(files==manifest(rows) and len(rows)==114 and sum(x.endswith('.rpm') for x in rows)==96,'prior manifest')
    names=verified(parent/'board-versions',rows['board-versions']).decode().splitlines()
    need(names==sorted(k[6:-4] for k in rows if k.startswith('board/')) and len(names)==42,'board')
    need(REVISED not in rows and rows.pop(PRIOR)==OLD,'observer baseline')
    rows[REVISED]=NEXT_RPM
    versions=('\n'.join(sorted(k[6:-4] for k in rows if k.startswith('board/')))+'\n').encode()
    rows['board-versions']=sha(versions)
    need(sum(k.startswith(('board/','kernel/','hybris/new/')) and k.endswith('.rpm') for k in rows)==49,'installed components')
    return rows,versions
def recipe(d):
    src=verified(d.parent/'init-delivery-20261219/joint1/run.sh',PREVIOUS).decode()
    rows,versions=metadata(d)
    src=change(src,OLD_LIST,sha(manifest(rows)))
    src=change(src,'0.1-1.hadk2.4 ]','''0.1-1.hadk2.8 ]
 [ "$(db -q --qf '%{SHA1HEADER}' adaptation-marble-dsme-temperature)" = '''+VER+''' ]
 echo "dsme_profile=${root##*/}|observer=1.hadk2.8|time_source=marble-iphb|services_started=0"''')
    src=change(src,IPHB+'  usr/lib64/dsme/marble-iphb.so',IPHB+'  usr/lib64/dsme/marble-iphb.so\n'+
               OBSERVER+'  usr/lib64/dsme/marble-thermal.so\n'+NEW+'  etc/dsme/modules.conf')
    src=change(src,'echo "input=verified','''[ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' '''+REVISED+''')" = "'''+REVISED[6:-4]+'|'+VER+'''" ]
rpm -qp --qf '%{PREIN}\\n' '''+REVISED+''' > "$w/thermal-pre"
echo "7d606af851b3f3969070302aa5dcfdbd2cd56c15d10e9f96c11620220acb0430  $w/thermal-pre" | "$bb" sha256sum -s -c -
echo "input=verified''')
    need('rpm --root "$root"' in src and '--noscripts --notriggers' in src and 'nodeps' not in src,'transaction')
    for body in (src,src.split("<<'BODY'\n")[1].split('\nBODY\n')[0]):
        subprocess.run(['sh','-n'],text=True,input=body,check=True)
    return {'mobile.sha256':manifest(rows),'board-versions':versions,'run.sh':src.encode()}
def supply(d):
    rows,versions=metadata(d)
    policy='board/adaptation-marble-init-policy-0.1-1.hadk2.7.aarch64.rpm'
    als='board/adaptation-marble-sensorfw-als-0.15.3-3.hadk2.6.aarch64.rpm'
    parts={'SHA256SUMS':manifest(rows),'board-versions':versions}
    for k,p in [('exercise.sh',DELIVERY/'exercise.sh'),(als,d.parent/'sensor-events-20261219/build16/hadk2.rpm'),
                (policy,d.parent/'init-delivery-20261219/build1/policy.rpm'),(REVISED,d/'pack1/hadk2.rpm')]:
        parts[k]=verified(p,rows[k])
    need(parts[REVISED]==verified(d/'pack2/hadk2.rpm',NEXT_RPM),'two copies')
    return rows,parts
def stream(d,proc,out):
    verified(here.parents[2]/'als/events/joint_policy.py','7dbf82c7a3511124e49b533168125a4735640409982775f6f11ca3bf42897879')
    from joint_policy import Sink
    rows,parts=live_source(d)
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
    payload=refreshed(d)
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
    need(d.name=='power-session-20261219' and os.getuid()!=0 and re.fullmatch('joint[0-9]+',sys.argv[3]),'workspace')
    folder=d/sys.argv[3]
    if sys.argv[1]=='--prepare' and len(sys.argv)==4:
        supply(d)
        files=refreshed(d)
        from joint_policy import Sink
        need(Sink.cap==1048576,'rate')
        folder.mkdir()
        for k,b in files.items():
            (folder/k).write_bytes(b)
            print(k,len(b),sha(b))
    elif sys.argv[1]=='--run' and len(sys.argv)==5:
        with Path(build.__file__).open('rb') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            sys.exit(go(d,folder,Path(sys.argv[4])))
    else:raise SystemExit('--prepare DIR jointN, or --run DIR jointN BINDING')
