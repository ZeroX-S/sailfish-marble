#!/usr/bin/env python3
"""Combine the launcher RPM, the prior measured launch inputs and the standalone LXC probe."""
from exercise import *
from publish import NEVRA
RPM='5acb172f1f3094e05c6e25399b83879b297eb5241feafa7dbe8f1b660fc7e99d'
HEADER='00873763aa7a0df39ec6e035c813dcc2fb1f0ceb'
def with_launch(d,n):
    envelope,parts=script(d,True)
    prev=sha(parts.pop('SHA256SUMS'))
    parts['policy.rpm']=checked(d/f'pack{n}/policy.rpm',RPM)
    s=parts['exercise.sh'].decode()
    s=s[:s.index('do_stage(){')]+(here/'launch.inc').read_text()+'\n'+s[s.index('(cd "$out";'):].split('do_stage --revert\n')[0]+'''apply_policy --view-withdraw
[ ! -e "$out" ] && [ ! -L "$out" ]
[ -z "$(find "$stage" -name '.hardware.*' -print -quit)" ]
cmp saved-base "$base"
(cd "$src"; "$bb" sha256sum -s -c "$pkg/host.sha256")
echo 'boundary=verified|files=217|hardware=unchanged|real_binder_opened=0|android_init=0'
'''
    s=change(s,'[ "$(stat -c %u:%g:%a "$stage")" = 0:0:700 ]\necho \'stage_isolated=1|host_mode=755|copy_mode=700\'',
             '[ "$(stat -c %u:%g:%a "$stage")" = 0:0:755 ]\necho \'stage_isolated=1|host_mode=755|copy_mode=755\'')
    parts['exercise.sh']=s.encode()
    t=change(parts['runtime.sh'].decode(),'[ "$(stat -c %a "$stage")" = 700 ]','[ "$(stat -c %a "$stage")" = 755 ]')
    # Use the section published by prepare.sh, not the package template.
    t=change(t,'cat "$pkg/scope.conf" >>"$config"', '''[ "$(wc -l < "$pkg/scope.conf")" = 41 ]
tail -n 41 "$out/android.conf" > "$defs/published"
cmp "$defs/published" "$pkg/scope.conf"
cat "$defs/published" >> "$config"
echo "lxc_source=published|prefix=isolated|entries=41"''')
    parts['runtime.sh']=t.encode()
    parts['SHA256SUMS']=manifest(parts)
    envelope=change(envelope,prev,sha(parts['SHA256SUMS']))
    for name in ('runtime.sh','guest.sh','exercise.sh','health.sh'):
        subprocess.run(['sh','-n'],input=parts[name],check=True)
    subprocess.run(['sh','-n'],input=envelope.encode(),check=True)
    return envelope,parts
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(len(sys.argv)==5 and d.name=='init-runtime-20261219' and sys.argv[3] in ('1','2') and re.fullmatch('combo[0-9]+',sys.argv[2]) and os.getuid()!=0,'DIR comboN build-number binding')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/sys.argv[2]
        s,entries=with_launch(d,sys.argv[3]);out.mkdir()
        (out/'envelope.sh').write_text(s)
        parts={}
        for k,b in entries.items():
            p=out/k;p.parent.mkdir(exist_ok=True,parents=True);p.write_bytes(b);parts[k]=p
        argv=build.transport(Path(sys.argv[4]))+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','4','91','taskset','-c','0','nice','-n','19','sh','-c',s])]
        r=build.send_paced(argv,parts,out)
        log=(r.stdout+r.stderr).decode(errors='replace')+f'phone_exit={r.returncode}\n'
        (out/'run.log').write_text(log)
        print('\n'.join(row[:186] for row in log.splitlines() if not re.match('^(source|seen)=',row))[-2350:])
        sys.exit(r.returncode)
