#!/usr/bin/env python3
"""Run the pinned renderer in a temporary RPM root and unprivileged client.
The production display receives registry, output and unattached buffers only.
"""
from native import *
import shlex,subprocess,json,tarfile,io
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
CLIENT='2e5c5aa6bf2c0ddaca34d43965d6fa4a3001c81923dc0ea793a1e4660654775c'
BASE=here.parent
RPM='adaptation-marble-private-turnip-26.1.0-2.aarch64.rpm'
RPMSHA='3ecde7d0cbdd362d288ab38696a4b32d5a01671ae02a5ca85b1980142103ec75'
def replace(s,k,v):
    check(s.count(k)==1,('hook',k))
    return s.replace(k,v)
def manifest(parts):
    return ''.join(digest(path)+'  '+k+'\n' for k,path in sorted(parts.items())).encode()
def recipe(d,mode,extra=None):
    check(mode in ('small','full','live-pair','private-v3'),'case')
    old=d.parent/'graphics-handoff-20261219'
    template=old/'release2-b/suite.sh'
    check(digest(template)=='851dc0bc848c227f5b94b932e39749cd14231c0d95cf4c9fa9a587808b53201a','verified release2 boundary')
    t=template.read_text()
    parts={RPM:old/'rpm4'/RPM,'client':d/'build1/client'}
    check(digest(parts['client'])==CLIENT and digest(parts[RPM])==RPMSHA,'identity')
    check(sha_marker(parts['client']) and json.loads((BASE/'release2.json').read_text())['rpm']==RPMSHA,'renderer revision')
    if extra:parts.update(extra)
    # Every invocation uses a fresh temporary directory, a private tracefs
    # instance and the libexec mount view from the audited package test.
    check((mode=='private-v3')==bool(extra),'isolated inputs')
    jobs={'small':'registry small','full':'registry full','live-pair':'registry small full','private-v3':'v3egl v3opaque v3alpha'}[mode]
    perms='client' if extra is None else 'client '+' '.join(sorted(extra))
    pin=hashlib.sha256(manifest(parts)).hexdigest()
    header=t[:t.index('echo "9426c47924')]
    tail=t[t.index('#!/bin/sh\n# Sourced in the per-run'):]
    header=replace(header,'before=$(state)',r'''[ "$boot" = '''+BOOT+r''' ]
grep -Fxq ID=sailfishos /etc/sailfish-release
[ "$(pidof lipstick)" = 14607 ] && [ "$(awk '{print $22}' /proc/14607/stat)" = 4401 ]
[ "$(stat -c %d:%i /run/display/wayland-0)" = 27:5340 ]
[ "$(cat "$kg/device/power/runtime_status")" = suspended ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
for job in /run/marble-alscc.* /run/marble-gpu.* /run/mbl-proto.*;do [ ! -e "$job" ] ||exit 41; done
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
echo "boundary=cpu0|nice=19|wayland_peer=14607|socket=27:5340"
before=$(state)''')
    header=replace(header,' cat "$t/tracing_on"',' stat -c %d:%i /run/display/wayland-0\n awk \'{print $22}\' /proc/14607/stat\n cat "$t/tracing_on"')
    tail=replace(tail,' tar -xf "$PROBE"',r''' tar -xf -
 echo "'''+pin+r'''  SHA256SUMS" |sha256sum -c -
 [ "$(find . -type f|wc -l)" = '''+str(len(parts)+1)+''' ]''')
    tail=replace(tail,' chmod 755 frames alpha-window alpha-server qt-window qt-server wayland-test',' chmod 755 '+perms)
    tail=replace(tail,' rpm -i --test "$rpm_file"\n','')
    tail=replace(tail,'production=test-only','production=unchanged')
    tail=replace(tail,'exec runuser -u defaultuser -- env -i PATH=',r'''exec runuser -u defaultuser -- env -i MARBLE_SERVER_PID=14607 PATH=''')
    anchor='case "$1" in\n warm|cold|finish|empty)'
    launch='''case "$1" in
 registry|small|full) exec "$PWD/client" "$1";;
 *) exit 2;;
esac'''
    if extra:
        tail=replace(tail,'mount --make-rprivate /\nmount --bind /usr/libexec', '''mount --make-rprivate /
# The server and client share a socketpair only. Hide the actual display.
mount -t tmpfs -o size=1m,mode=0700,nosuid,nodev,noexec tmpfs /run/display
[ ! -e /run/display/wayland-0 ] ||exit 44
mount --bind /usr/libexec''')
        launch='''case "$1" in
 v3egl) exec "$PWD/v3server" egl;;
 v3opaque) exec "$PWD/v3server" opaque;;
 v3alpha) exec "$PWD/v3server" alpha;;
 *) exit 2;;
esac'''
    a=tail.index(anchor);b=tail.index('\nCLIENT\n',a)
    tail=tail[:a]+launch+tail[b:]
    a=tail.index('runtime_case(){')
    b=tail.index('rollback_package(){',a)
    case=r'''runtime_case(){
 for job in JOBS;do
  is_idle
  [ "$(cat "$kg/device/power/runtime_status")" = suspended ]
  [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 355 ]
  phase "pkg-$job"
  rc=0
  "$bb" timeout -k 2 20 unshare -m --net --ipc --propagation private sh "$w/run-view" "$job" > "$job.out" 2>"$job.err" ||rc=$?
  cat "$job.out"
  cat "$job.err"
  echo "test=pkg-$job|rc=$rc"
  if [ "$rc" -ne 0 ] || [ -s "$job.err" ] || [ -e "$path" ];then return 34;fi
  sleep 1
  is_idle
  counters "pkg-$job"
  [ -z "$(tr -d ' 0\n' < "$kg/gpufaults")" ] ||exit 35
 done
}
'''.replace('JOBS',jobs)
    tail=tail[:a]+case+tail[b:]
    tail=replace(tail,'\nruntime_case\nphase done','\nstatus=0\nset +e\n( set -e; runtime_case )\nstatus=$?\nset -e\nphase done')
    tail=replace(tail,'rollback_package\necho "trace_done','rollback_package\n[ "$status" = 0 ] ||exit "$status"\necho "trace_done')
    script=header+tail
    check('PROBE' not in script and 'rpm --root "$root"' in script and 'unshare -m --net --ipc --propagation private' in script,'scope')
    check('--noscripts --notriggers' in script and 'db -e "$pkg"' in script and 'echo 0 > "$inst/tracing_on"' in script,'rollback')
    subprocess.run(['sh','-n'],input=script,text=True,check=True,timeout=4)
    return script,parts
def sha_marker(p):
    b=p.read_bytes()
    check(b[:6]==b'\x7fELF\x02\x01' and b[18:20]==b'\xb7\x00','AArch64')
    check(all(x not in b for x in [b'wl_surface_interface',b'eglSwapBuffers',b'wl_seat_interface',b'eglCreateWindowSurface',b'wl_compositor_interface']), 'visible surface')
    return True
def execute(d,out,binding,mode,extra=None):
    s,items=recipe(d,mode,extra)
    out.mkdir()
    (out/'suite.sh').write_text(s)
    (out/'SHA256SUMS').write_bytes(manifest(items))
    items['SHA256SUMS']=out/'SHA256SUMS'
    command=build.transport(binding)+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','4','110','taskset','-c','0','nice','-n','19','sh','-c',s])]
    result=build.send_paced(command,items,out)
    text=(result.stdout+result.stderr).decode(errors='replace')+f'phone_probe_exit={result.returncode}|case={mode}\n'
    (out/'suite.log').write_text(text)
    print('\n'.join(l for l in text.splitlines() if not re.match(r'^\d+\.\d+ ',l))[-3400:])
    return result.returncode
if __name__=='__main__':
    os.umask(0o077)
    check(len(sys.argv)==6 and re.fullmatch(r'trial[0-9]+',sys.argv[3]),'MODE DIR trialN binding size')
    d=Path(sys.argv[2]).resolve()
    check(os.getuid()!=0 and d.name=='graphics-client-20261219','client folder')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        if sys.argv[1]=='--show':
            print(recipe(d,sys.argv[5])[0])
        else:
            check(sys.argv[1]=='--test','--test only')
            sys.exit(execute(d,d/sys.argv[3],Path(sys.argv[4]),sys.argv[5]))
