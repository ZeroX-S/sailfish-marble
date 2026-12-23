#!/usr/bin/env python3
"""Run a private LXC reader on top of the real phone-side policy compiler."""
from pathlib import Path
import os,sys,io,hashlib,re,tarfile,subprocess,shlex,fcntl
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parents[2]/'als/events'))
import build
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def need(ok,s):
    if not ok:raise ValueError(str(s))
def sha(b):return hashlib.sha256(b).hexdigest()
def checked(p,h):
    b=p.read_bytes()
    need(not p.is_symlink() and sha(b)==h,p)
    return b
def change(s,a,b):
    need(s.count(a)==1,a)
    return s.replace(a,b)
def old(d):
    raw=checked(d.parent/'init-delivery-20261219/case2/trial.tar','bf27b5836287bde9843a07b2e87a58d225af06bacaeca47699001c65f03f6ab7')
    with tarfile.open(fileobj=io.BytesIO(raw)) as arc:
        parts={f.name:arc.extractfile(f).read() for f in arc if f.isfile()}
    old=parts.pop('SHA256SUMS')
    need(old==manifest(parts) and len(parts)==7,'manifest')
    need(sha(parts['policy.rpm'])=='96b157f72d6ff4935ac51241f36ed7be8a82280ceb91ea7396d68c7cde63696b','RPM')
    need(sha(parts['exercise.sh'])=='7648b2b9edfdc74d54677ab7a231e81c0b5c31b4e8fedfb29a4452b5d19e6019','delivery')
    return parts
def manifest(b):return ''.join(sha(v)+'  '+k+'\n' for k,v in sorted(b.items())).encode()
def script(d,health=False):
    parts=old(d)
    fragment=parts['exercise.sh'].decode().split('refuse duplicate occupied\n')[0]
    need(fragment.endswith("echo 'parser=STOPPED|executed=0'\n"),'prior proof')
    fragment+='''[ "$(stat -c %u:%g:%a /run/marble-halium)" = 0:0:755 ]
[ "$(stat -c %u:%g:%a "$stage")" = 0:0:700 ]
echo 'stage_isolated=1|host_mode=755|copy_mode=700'
"$bb" timeout -k 2 24 unshare --mount --net --ipc --uts --propagation private --fork --kill-child sh "$3/runtime.sh" "$3"
[ ! -e /run/marble-halium/hardware-policy ]
[ "$(stat -c %u:%g:%a /run/marble-halium)" = 0:0:755 ]
cmp "$base" /run/marble-halium/android.conf
do_stage --revert
clean
(cd "$src"; "$bb" sha256sum -s -c "$pkg/host.sha256")
echo "boundary=verified|files=217|hardware=unchanged|binder_opened=0|android_init=0"
'''
    parts['exercise.sh']=fragment.encode()
    for k in ('guest.sh','runtime.sh'):parts[k]=(here/k).read_bytes()
    if health:
        from health_case import add_client
        add_client(d,parts)
    parts['SHA256SUMS']=manifest(parts)
    s=checked(here.parent/'delivery/standalone.sh','4e8f9e9f97093cf324b54af6b643b700140b0cf563f027819bbf4e90b076f66d').decode()
    s=change(s,'echo "ARCHIVE_SHA  $PROBE"|sha256sum -c -\n','')
    s=change(s,'tar -xf "$PROBE"','''"$bb" timeout -k 1 6 tar -xf -
echo "'''+sha(parts['SHA256SUMS'])+'''  SHA256SUMS" |sha256sum -c -''')
    s=change(s,'sh ./exercise.sh "$PWD/ram/try" "$PWD/ram/board"','sh ./exercise.sh "$PWD/ram/try" "$PWD/ram/board" "$PWD"')
    s=change(s,'mode=0700,size=16m,nodev,nosuid','mode=0700,size=24m,nodev,nosuid')
    s=change(s,'tmpfs_mib=16','tmpfs_mib=24')
    for name,b in parts.items():
        if name in ('runtime.sh','guest.sh','exercise.sh'):subprocess.run(['sh','-n'],input=b,check=True)
    subprocess.run(['sh','-n'],input=s.encode(),check=True)
    return s,parts
def run(d,out,binding):
    s,parts=script(d,out.name.startswith('client'));out.mkdir()
    (out/'envelope.sh').write_text(s)
    inputs={}
    for k,b in parts.items():
        p=out/k;p.parent.mkdir(exist_ok=True,parents=True);p.write_bytes(b);inputs[k]=p
    argv=build.transport(binding)+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','4','88','taskset','-c','0','nice','-n','19','sh','-c',s])]
    result=build.send_paced(argv,inputs,out)
    log=(result.stdout+result.stderr).decode(errors='replace')+f'phone_exit={result.returncode}\n'
    (out/'run.log').write_text(log)
    print('\n'.join(row[:205] for row in log.splitlines() if not re.match('^(source|seen)=',row))[-2750:])
    return result.returncode
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(os.getuid()!=0 and d.name=='init-runtime-20261219','workspace')
    if sys.argv[1]=='--inspect':
        s,parts=script(d)
        print(s)
        for k,v in parts.items():print(k,len(v),sha(v))
    else:
        need(sys.argv[1]=='--run' and len(sys.argv)==5 and re.fullmatch('(case|client)[0-9]+',sys.argv[3]),'--run DIR caseN BINDING')
        with Path(build.__file__).open('rb') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            sys.exit(run(d,d/sys.argv[3],Path(sys.argv[4])))
