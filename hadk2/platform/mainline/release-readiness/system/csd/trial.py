#!/usr/bin/env python3
"""Private SSU configuration view and test-only CSD RPM transaction."""
from index import *
import fcntl,shlex
sys.path.insert(0,str(here.parents[1]/'als/events'))
import build
FILES={'90-marble-hw-settings.ini':'88dca572c0f6431a3045d4a51824416cd6c0af542347ac109156c3df2ee1787a',
       '91-marble-core-hw-settings.ini':'8f11f732da6aa7d9e0ede5d5454344787605f848542f95efe72dd708ffb9acc6',
       '92-marble-verified-hw-settings.ini':'ffb73d9911714f634763d0fec5803e0c5d992bc51a0912432db76c2f9c9d82bf'}
def textfiles(d):
    parents=[d.parent/'release-official-lvm2-v5/source/battery-native',here.parents[2]/'hardware-capabilities',here.parents[2]/'hadk-audit/packages']
    return [check(parent/f,h).decode() for parent,(f,h) in zip(parents,FILES.items())]
def files(d,stage):
    need(len(textfiles(d))==3,'hw input')
    p=stage/'settings.sha256';p.write_text(''.join(f'{h}  {n}\n' for n,h in FILES.items()))
    parts={'settings.sha256':p,'replay.sh':here/'replay.sh','csd.rpm':tool(d),'plugin.rpm':tool(d,name='qt5-qtmultimedia-plugin-mediaservice-gstmediacapture'),'content.rpm':tool(d,name='csd-content-default')}
    manifest=stage/'receipt'
    manifest.write_text(''.join(f'{build.digest(p)}  {k}\n' for k,p in sorted(parts.items())))
    parts['receipt']=manifest
    cmd=(here/'trial.sh').read_text().replace('PIN  receipt',build.digest(manifest)+'  receipt')
    need('db --test -i --noscripts --notriggers' in cmd and 'rpm -i ' not in cmd,'no install')
    subprocess.run(['sh','-n'],text=True,input=cmd,check=True)
    (stage/'trial.sh').write_text(cmd)
    return cmd,parts
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(len(sys.argv)==5 and d.name=='csd-20261219' and sys.argv[1]=='--test-only' and re.fullmatch('trial[0-9]+',sys.argv[3]) and os.getuid()!=0,'workspace')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/sys.argv[3];out.mkdir()
        cmd,items=files(d,out)
        argv=build.transport(Path(sys.argv[4]))+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','3','156','taskset','-c','0','nice','-n','19','sh','-c',cmd])]
        proc=build.send_paced(argv,items,out)
        log=(proc.stdout+proc.stderr).decode(errors='replace')+f'phone_exit={proc.returncode}\n'
        (out/'trial.log').write_text(log)
        print('\n'.join(row[:170] for row in log.splitlines() if not row.startswith(('minus=','merge=','fallback=')))[-1600:])
        sys.exit(proc.returncode)
