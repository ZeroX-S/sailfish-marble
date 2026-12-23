#!/usr/bin/env python3
"""Derive only the private stage-2 probe from the frozen launcher RPM transaction."""
from pathlib import Path
import sys,os,shlex,subprocess,re,fcntl
src=Path(__file__).resolve().parent
sys.path.insert(0,str(src.parent/'harness'))
from combo import with_launch,change,manifest,sha,need,build,checked

def stage(d, n, mode):
    need(d.name=='halium-loops-20261219' and n in ('1','2'), 'workspace')
    need(mode in ('preflight','events','health','missing','stock','named'),mode)
    s,bundle=with_launch(d.parent/'init-runtime-20261219',n)
    before=sha(bundle.pop('SHA256SUMS'))
    need(before=='7982981e9370ba47380e3f4b3276098d99004ed77d4e43364d40d1bab74fac7e','unstable envelope')
    for k in ('dispatch','guest.sh','runtime.sh','health.sh'):del bundle[k]
    task=change(bundle.pop('exercise.sh').decode(),'This entry point never starts a service.', 'Only the isolated child may execute the restricted Android rules.')
    task=change(task,'real_binder_opened=0|android_init=0','real_binder_opened=0|live_init_modified=0')
    task=change(task,'timeout -k 2 35 unshare','timeout -k 2 44 unshare')
    bundle['exercise.sh']=task.encode()
    for name in ('runtime.sh','enter.sh','preflight.sh','observe.sh','measure.sh','input.sha256'):
        bundle[name]=(src/name).read_bytes()
    bundle['runtime.sh']=change(bundle['runtime.sh'].decode(),'REAP_SCRIPT',(src/'links.inc').read_text()+(src/'reap.inc').read_text()).encode()
    if mode in ('health','missing','stock','named'):
        bundle['diagnostic']=checked(d/'build1/diagnostic','5db4346a781639c287fd8decb5997cfc0ab3072f9a2f720d91df29348385c73d')
    bundle['mode']=(mode+'\n').encode()
    bundle['SHA256SUMS']=manifest(bundle)
    s=change(s,before,sha(bundle['SHA256SUMS']))
    s=change(s,'mode=0700,size=24m','mode=0700,size=72m')
    s=change(s,'tmpfs_mib=24','tmpfs_mib=72')
    s=change(s,'[ "$(lxc-info -n android -pH)" = 1445 ]','''[ "$(lxc-info -n android -pH)" = 1445 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2600000 ]
grep -Fxq root:500000:200000 /etc/subuid
grep -Fxq root:500000:200000 /etc/subgid
for c in gcc cc1 make ld rpmbuild;do ! pidof "$c" >/dev/null || exit 36;done''')
    s=change(s,'    sha256sum /run/marble-halium/android.conf','''    for key in kernel/kptr_restrict vm/mmap_rnd_bits vm/mmap_rnd_compat_bits;do echo "host=$key|value=$(cat /proc/sys/$key)";done
    echo "host_pidns=$(readlink /proc/1/ns/pid)|host_userns=$(readlink /proc/1/ns/user)|host_init_start=$(awk '{print $22}' /proc/1445/stat)"
    sha256sum /run/marble-halium/android.conf''')
    for name,raw in {**bundle,'envelope.sh':s.encode()}.items():
        if name.endswith('.sh'):subprocess.run(['sh','-n'],input=raw,check=True)
    return s,bundle

def main():
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    name,n,mode=sys.argv[2:5]
    need(re.fullmatch('test[0-9]+',name) and os.getuid()!=0,'case')
    s,bundle=stage(d,n,mode)
    if len(sys.argv)==5:
        print(bundle['SHA256SUMS'].decode(),end='');return 0
    need(len(sys.argv)==6,'arguments')
    out=d/name
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out.mkdir()
        (out/'envelope.sh').write_text(s)
        paths={}
        for k,v in bundle.items():
            p=out/k;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(v);paths[k]=p
        argv=build.transport(Path(sys.argv[5]))+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','5','90','taskset','-c','0','nice','-n','19','sh','-c',s])]
        r=build.send_paced(argv,paths,out)
        result=(r.stdout+r.stderr).decode(errors='replace')+f'phone_exit={r.returncode}\n'
        (out/'run.log').write_text(result)
        print(result[-3400:])
        return r.returncode

if __name__=='__main__':sys.exit(main())
