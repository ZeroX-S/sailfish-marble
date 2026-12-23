#!/usr/bin/env python3
"""Exercise the opt-in v10 launch policy in the v9 isolated init environment."""
from runner import stage,src,sha,checked,manifest,change,need,build
from policy10 import render,NEVRA,INPUT,OUTPUT,HEALTH
from pathlib import Path
import os,sys,re,fcntl,shlex,subprocess
PIN='e998c19d07358c5dffc91b8388065e1e684573143413fbd7d180c2e4bf318dd3'
HEADER='f8c1d43a0075f52c2e2573438ec1794a1eea523b'
def prepare(d,n):
    inputs,rule=render(d)
    s,b=stage(d,n,'health')
    sums=sha(b.pop('SHA256SUMS'))
    rpm=d/f'pack{n}'
    b['policy.rpm']=checked(rpm/'policy.rpm',PIN)
    for k,v in inputs.items():need((rpm/k).read_bytes()==v,k)
    task=b['exercise.sh'].decode()
    task=change(task,'cp "$base" saved-base',(src/'capacity-trial.inc').read_text()+'\ncp "$base" saved-base')
    task=change(task,'rm "$out/foreign"','rm "$out/foreign"\n'+(src/'capacity-control.inc').read_text())
    task=change(task,'cat /run/marble-halium/android.conf "$pkg/scope.conf" |cmp',r'''{ cat /run/marble-halium/android.conf "$pkg/scope.conf";printf '%s\n' "$last"; } |cmp''')
    task=change(task,'|entries=41|roles=','|entries=42|roles=')
    task=change(task,'apply_policy --view-withdraw','''echo "$health_hash  $src/$provider"|sha256sum -c -
cmp "$src/$provider" "$copy/$provider"
echo "$result_hash  $out/health-capacity.so"|sha256sum -c -
apply_policy --view-withdraw''')
    runtime=b['runtime.sh'].decode()
    runtime=change(runtime,'80bfb042a316740c3b5e15a90812a9991436d1951d4464fb64164b9642d619db',sha(inputs['policy/candidate.sha256']))
    runtime=change(runtime,'stage2=$mode|policy=9|files=41','stage2=capacity|policy=10|files=42')
    runtime=change(runtime,'for n in runtime i18n tzdata art vndk.current vndk.v32;do\n path=$n', '''provider=vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
[ -f "$out/health-capacity.so" ] && [ ! -L "$out/health-capacity.so" ]
[ "$(tail -1 "$out/android.conf")" = "lxc.mount.entry = /run/marble-halium/hardware-policy/health-capacity.so $provider none bind,ro,nosuid,nodev 0 0" ]
mount --bind "$out/health-capacity.so" "$provider"
mount -o remount,bind,ro,nosuid,nodev "$provider"
[ "$(stat -Lc %d:%i "$out/health-capacity.so")" = "$(stat -Lc %d:%i "$provider")" ]
[ ! -e dev/marble-health-qcom-battmgr-capacity ] && [ ! -L dev/marble-health-qcom-battmgr-capacity ]
echo "'''+OUTPUT+'''  $provider" |sha256sum -c -
echo "capacity_mounted=$(stat -Lc %d:%i "$provider")|readonly=1"
for n in runtime i18n tzdata art vndk.current vndk.v32;do
 path=$n''')
    runtime=change(runtime,'''   if grep -Fq '/vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so' /proc/"$kid"/maps;then''',
    '''   inode=$(stat -Lc %i "$out/health-capacity.so")
   dev=$(stat -Lc %d "$out/health-capacity.so")
   [ "$dev" -lt 256 ] ||return 1
   devhex=$(printf '00:%02x' "$dev")
   awk -v n="$inode" '$5==n || index($6,"health@2.0-impl-2.1-qti.so"){print "provider_segment="$2"|device="$4"|inode="$5"|file="$6}' /proc/"$kid"/maps
   if awk -v id="$inode" -v d="$devhex" '$5==id && $2~/x/ && $4==d{n++} END{exit !n}' /proc/"$kid"/maps;then
    echo "mapped_capacity=$inode|executable=1"''')
    # Keep health as the internal mode: changing that variable must not create an alias.
    observe=change(b['observe.sh'].decode(),'sample after','''sample after
attr=/dev/marble-health-qcom-battmgr-capacity
supply=/sys/class/power_supply
[ ! -e "$supply/battery" ] && [ ! -L "$supply/battery" ] ||exit 101
[ "$(readlink "$attr")" = "$supply/qcom-battmgr-bat/capacity" ] ||exit 102
[ "$(stat -Lc %d:%i "$attr")" = "$(stat -Lc %d:%i "$supply/qcom-battmgr-bat/capacity")" ] ||exit 103
echo "capacity_path=$(readlink "$attr")|inode=$(stat -Lc %i "$attr")|sysfs_names=$(ls "$supply"|wc -l)"
echo "'''+OUTPUT+'''  /vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so" |sha256sum -c -''')
    for k,v in [('observe.sh',observe),('exercise.sh',task),('runtime.sh',runtime)]:
        b[k]=v.encode()
        subprocess.run(['sh','-n'],input=b[k],check=True)
    b['SHA256SUMS']=manifest(b)
    s=change(s,sums,sha(b['SHA256SUMS']))
    s=change(s,'rpm2cpio policy.rpm > ram/contents','''[ "$(rpm -qp --qf "%{NEVRA}|%{SHA1HEADER}" policy.rpm)" = "'''+NEVRA+'|'+HEADER+'''" ]
    rpm2cpio policy.rpm > ram/contents''')
    subprocess.run(['sh','-n'],input=s.encode(),check=True)
    return s,b

def run(d,name,n,binding):
    need(d.name=='halium-loops-20261219' and re.fullmatch('cap[0-9]+',name) and os.getuid()!=0,'workspace')
    s,bundle=prepare(d,n);out=d/name
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out.mkdir()
        (out/'envelope.sh').write_text(s)
        paths={}
        for k,v in bundle.items():
            p=out/k;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(v);paths[k]=p
        argv=build.transport(binding)+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','5','90','taskset','-c','0','nice','-n','19','sh','-c',s])]
        r=build.send_paced(argv,paths,out)
        result=(r.stdout+r.stderr).decode(errors='replace')+f'phone_exit={r.returncode}\n'
        (out/'run.log').write_text(result)
        for line in result.splitlines():
            if re.match('^(capacity_|mapped_|provider_|actual=|private_exit|marker=|positive=|observed_|profile_|withdrawal_|cleanup|phone_exit|rodata|observer_exit|.*(ERROR|FAILED|errno|opened battery|health-input|policy_error))',line):print(line)
        if r.returncode:print(result[-1460:])
        return r.returncode
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    if len(sys.argv)==3: print(prepare(d,sys.argv[2])[1]['SHA256SUMS'].decode())
    else:sys.exit(run(d,sys.argv[2],sys.argv[3],Path(sys.argv[4])))
