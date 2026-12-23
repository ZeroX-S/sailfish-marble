#!/usr/bin/env python3
"""Compare only fixed startup selectors on the phone, emitting no property values."""
from candidate import derive,Path,sha,re,sys,need,here,BLOCKED,BOOT,sections,POST
from analyze import exact
import shlex,subprocess,os,json
DIRECT={'start','exec','exec_background','exec_start','restart','insmod','class_start','interface_start','trigger','enable','class_restart'}
def select(files):
    found=[]
    for f,n,h,actions in sections({k:b for k,b in files.items() if k!=POST}):
        if h[0]!='on' or not h[1].startswith('property:'):continue
        for i,k in actions:
            if k[0] not in DIRECT:continue
            cond=[]
            for p in h[1:]:
                if p=='&&':continue
                m=re.fullmatch(r'property:([A-Za-z0-9_.-]+)=([A-Za-z0-9_.-]+|\*|"")',p)
                need(m,h);cond.append([m[1],m[2].strip('"')])
            need(len(cond)*2==len(h),h)
            subject=k[k.index('--')+1] if k[0] in ('exec','exec_background') and '--' in k else k[1]
            found.append(dict(origin=f,line=i,selector=cond,action=k[0],target=subject))
    return found
def script(items):
    expressions=sorted(set(tuple(pair) for item in items for pair in item['selector']))
    body="""#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\\000' '\\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
/usr/libexec/marble-official/busybox timeout -k 1 12 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
[ "$(getprop ro.build.version.sdk)" = 32 ]
for step in 1 2;do
 echo "snapshot=$step|at=$(cut -d' ' -f1 /proc/uptime)"
"""
    for index,(key,value) in enumerate(expressions):
        cond='-n "$val"' if value=='*' else '"$val" = '+shlex.quote(value)
        body+=f' val=$(getprop {shlex.quote(key)})\n if [ {cond} ];then echo match={index};else echo miss={index};fi\n'
    body+=''' [ "$step" = 2 ] ||sleep 1
done
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
'''
    subprocess.run(['sh','-n'],input=body,text=True,check=True,timeout=2)
    return body,expressions
def evaluate(items,expressions,s):
    exact(s,'boot='+BOOT+'|init=1445','end='+BOOT+'|init=1445')
    values=re.findall(r'^snapshot=([12])\|at=([\d.]+)\n((?:^(?:match|miss)=\d+\n)+)',s,re.M)
    need(len(values)==2 and values[0][0]=='1' and values[1][0]=='2','capture')
    need(1<=float(values[1][1])-float(values[0][1])<=9 and values[0][2]==values[1][2],'selector change')
    keys=values[0][2].splitlines()
    need([int(row.split('=')[1]) for row in keys]==list(range(len(expressions))),'selector coverage')
    active={expressions[i] for i,x in enumerate(keys) if x.startswith('match=')}
    return [item for item in items if all(tuple(p) in active for p in item['selector'])]
def inventory(d):
    a,p,_=derive(d)
    stock=select(a);next_=select(a|p)
    cmd,fields=script(stock+next_)
    return cmd,fields,stock,next_
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve();cmd,fields,before,after=inventory(d)
    if sys.argv[2:] == ['--prepare']:
        with (d/'selectors.sh').open('x') as f:f.write(cmd)
        print(len(fields),len(before),len(after))
    else:
        need(cmd==(d/'selectors.sh').read_text(),'source')
        f,=d.glob('init-selectors-*.log')
        s=f.read_text();old=evaluate(before,fields,s);new=evaluate(after,fields,s)
        need(not any(item['target'] in BLOCKED for item in new),'owner conflict')
        print(json.dumps(dict(before=len(before),after=len(after),filters=len(fields),snapshots=2,matches_before=old,
          matches_after=new,static_only=True),indent=2,sort_keys=True))
