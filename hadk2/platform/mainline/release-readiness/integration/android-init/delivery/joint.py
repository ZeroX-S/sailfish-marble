#!/usr/bin/env python3
"""Add the scriptlet-free policy to the prior 48-component temporary RPM roots."""
from trial import *
import json,shlex,time
MANIFEST='fdcd789dd2c03403950edb94f70860324e8c4d57573f7cbaef46d48455ebb41f'
SCRIPT='ae009b6c27de16473c20e765c917531e31d969bc24b4c3409b8732a8b3c472ed'
EXERCISE='7648b2b9edfdc74d54677ab7a231e81c0b5c31b4e8fedfb29a4452b5d19e6019'
NEW='board/'+NEVRA+'.rpm'
ALS='board/adaptation-marble-sensorfw-als-0.15.3-3.hadk2.6.aarch64.rpm'
def metadata(d):
    prior=d.parent/'sensor-events-20261219/policy-joint'
    rows={s[66:]:s[:64] for s in checked(prior/'mobile.sha256',MANIFEST).decode().splitlines()}
    names=checked(prior/'board-versions',rows['board-versions']).decode().splitlines()
    need(len(rows)==112 and names==sorted(k[6:-4] for k in rows if k.startswith('board/')) and NEVRA not in names,'prior')
    rows[NEW]=RELEASE
    rows['exercise.sh']=EXERCISE
    versions=('\n'.join(sorted(names+[NEVRA]))+'\n').encode()
    rows['board-versions']=sha(versions)
    need(len(rows)==114 and len(names)==41 and sum(f.endswith('.rpm') for f in rows)==96,'inventory')
    return rows,versions

def command(d,rows):
    s=checked(d.parent/'sensor-events-20261219/policy-joint/run.sh',SCRIPT).decode()
    def edit(a,b,n=1):
        nonlocal s
        need(s.count(a)==n,('unexpected hook',a,s.count(a)))
        s=s.replace(a,b)
    edit(MANIFEST,sha(manifest(rows)))
    edit(' -l)" = 113 ]',' -l)" = 115 ]')
    edit('rpm_count=95','rpm_count=96\npolicy='+NAME)
    edit('"$rpm_count" = 95','"$rpm_count" = 96',4)
    edit('db -V $names "$kernel" "$usb" $hyb_names','db -V $names "$kernel" "$usb" "$policy" $hyb_names')
    edit(' -eq 797 ]',' -eq 798 ]')
    edit('|headers=797|common=796|','|headers=798|common=797|')
    edit('|candidate_only=48|','|candidate_only=49|')
    edit('|rpm_verify=42|','|rpm_verify=43|')
    edit('|rpm_install_verify_erase=43|','|rpm_install_verify_erase=44|')
    edit('live_state(){','''live_state(){
 echo "lxc=$(lxc-info -n android -pH)"
 sha256sum /run/marble-halium/android.conf /usr/libexec/marble-official/start-android
 for name in hwservicemanager pulseaudio lipstick mce sensorfwd dsme-server usb_moded;do
   p=$(pidof "$name")
   echo "pid=$name|$p|$(awk '{print $22}' /proc/"$p"/stat)"
 done''')
    edit('initial=$(live_state)','''[ "$(lxc-info -n android -pH)" = 1445 ] && [ ! -e /run/marble-halium/hardware-policy ] && [ ! -e /usr/share/marble-init-policy ] ||exit 59
initial=$(live_state)''')
    edit(' echo "cleanup=$res"',''' [ ! -e /run/marble-halium/hardware-policy ] && [ ! -e /usr/share/marble-init-policy ] || res=93
 echo "cleanup=$res"''')
    edit('db -qa --qf "$qf" |sort >','''[ "$(db -q --qf '%{NEVRA}|%{SHA1HEADER}' "$policy")" = "'''+NEVRA+'|'+HEADER+'''" ]
 [ -z "$(rpm -qp --scripts board/adaptation-marble-init-policy-*.rpm)" ]
 [ -z "$(rpm -qp --triggers board/adaptation-marble-init-policy-*.rpm)" ]
 echo "installed_policy=${root##*/}|header='''+HEADER+'''|hooks=absent"
 "$bb" timeout -k 2 41 unshare --net --ipc --fork --kill-child sh exercise.sh "$w/try" "$root"
 [ ! -e "$w/try" ] && [ "$(lxc-info -n android -pH)" = 1445 ]
 cooldown policy
 db -qa --qf "$qf" |sort >''')
    edit('db -e --test "$usb"\ndb -e "$usb"', '''if db -U --oldpackage --test old/*.rpm $hyb_old > "$w/reject" 2>&1;then exit 54;fi
grep -Fq "$policy" "$w/reject"
echo "negative=downgrade-before-policy-removal-rejected"
db -e --test "$policy"
db -e "$policy"
[ ! -e "$root/usr/share/marble-init-policy" ] && [ ! -L "$root/usr/share/marble-init-policy" ]
[ "$(db -qa|wc -l)" -eq 797 ]
echo "removed=policy|root=upgrade|headers=797|payload_paths=0"
db -e --test "$usb"
db -e "$usb"''')
    edit('$names "$conf" "$kernel" "$usb"','$names "$conf" "$kernel" "$usb" "$policy"',2)
    edit('snapshot afterclean','''[ ! -e "$root/usr/share/marble-init-policy" ] && [ ! -L "$root/usr/share/marble-init-policy" ]
echo "removed=policy|root=clean|headers=754|payload_paths=0"
snapshot afterclean''')
    edit('echo "input=verified','''[ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' board/adaptation-marble-init-policy-*.rpm)" = "'''+NEVRA+'|'+HEADER+'''" ]
[ -z "$(rpm -qp --filetriggers board/adaptation-marble-init-policy-*.rpm)" ]
echo "input=verified''')
    edit('space=$(mktemp', '''for c in cc1 cc1plus gcc g++ make ld rpmbuild ninja;do if pidof "$c" >/dev/null;then exit 66;fi;done
space=$(mktemp''')
    edit('timeout -k 7 385','timeout -k 7 405')
    need(s.count('--root "$root"')==2 and '--noscripts --notriggers' in s and 'nodeps' not in s,'disposable transactions only')
    for body in [s,s.split("<<'BODY'\n")[1].split('\nBODY\n')[0]]:
        subprocess.run(['sh','-n'],text=True,input=body,check=True,timeout=4)
    return s
def files(d):
    rows,versions=metadata(d)
    return {'run.sh':command(d,rows).encode(),'mobile.sha256':manifest(rows),'board-versions':versions}
def replacements(d,rows,version):
    ld=d.parent/'sensor-events-20261219'
    p=checked(d/'build1/policy.rpm',RELEASE)
    need(checked(d/'build2/policy.rpm',RELEASE)==p,'packaging')
    return {NEW:p,'exercise.sh':checked(HERE/'exercise.sh',EXERCISE),
        ALS:checked(ld/'build16/hadk2.rpm',rows[ALS]),'board-versions':version,'SHA256SUMS':manifest(rows)}
def transfer(d,proc,folder):
    checked(LIGHT/'joint_policy.py','7dbf82c7a3511124e49b533168125a4735640409982775f6f11ca3bf42897879')
    from joint_policy import Sink
    rows,version=metadata(d)
    parts=replacements(d,rows,version)
    source=d.parent/'sensor-events-20261219/integration/mobile.tar'
    sink=Sink(proc.stdin.fileno())
    with tarfile.open(source,'r:') as src,tarfile.open(mode='w|',fileobj=sink,bufsize=65536,format=tarfile.USTAR_FORMAT) as out:
        entries={x.name:x for x in src}
        need(len(entries)==len(src.members)==113,'source count')
        for key in sorted([*rows,'SHA256SUMS']):
            need(not key.startswith('/') and '..' not in Path(key).parts,key)
            item=tarfile.TarInfo(key);item.mode=0o600;item.mtime=1796083200
            if key in parts:
                item.size=len(parts[key]);out.addfile(item,io.BytesIO(parts[key]))
            else:
                entry=entries[key]
                need(entry.isfile() and 0<entry.size<80*1024*1024,key)
                item.size=entry.size;out.addfile(item,src.extractfile(entry))
    proc.stdin.close()
    elapsed=time.monotonic()-sink.start
    need(sink.total/elapsed<=sink.cap,'rate exceeded')
    record=dict(bytes=sink.total,elapsed=round(elapsed,2),limit=sink.cap,sha256=sink.hash.hexdigest())
    (folder/'sent.json').write_text(json.dumps(record,sort_keys=True)+'\n')
    print(record,flush=True)
def run(d,folder,binding):
    build,_,_=runner()
    cmd=build.transport(binding)
    for k,b in files(d).items():need((folder/k).read_bytes()==b,k)
    cmd.append(shlex.join(['sh','-c',(folder/'run.sh').read_text()]))
    with (folder/'run.log').open('xb') as log,subprocess.Popen(cmd,stdin=subprocess.PIPE,stdout=log,stderr=subprocess.STDOUT,bufsize=0) as proc:
        try:
            transfer(d,proc,folder);rc=proc.wait(timeout=238)
        except BrokenPipeError:
            rc=proc.wait(timeout=14) or 90
        except BaseException:
            if proc.poll() is None:proc.kill()
            raise
        log.write(f'phone_exit={rc}\n'.encode())
        return rc
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='init-delivery-20261219' and os.getuid()!=0 and re.fullmatch('joint[0-9]+',sys.argv[3]),'new folder required')
    folder=d/sys.argv[3]
    if sys.argv[1]=='--prepare' and len(sys.argv)==4:
        replacements(d,*metadata(d))
        payload=files(d);folder.mkdir()
        for k,b in payload.items():
            (folder/k).write_bytes(b)
            print(k,len(b),sha(b))
    elif sys.argv[1]=='--run' and len(sys.argv)==5:
        with (LIGHT/'build.py').open('rb') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            sys.exit(run(d,folder,Path(sys.argv[4])))
    else:raise SystemExit('--prepare DIR jointN, or --run DIR jointN BINDING')
