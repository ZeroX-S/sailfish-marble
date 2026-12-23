#!/usr/bin/env python3
"""Exercise current-ABI scriptlets only in a fresh, isolated RPM root."""
from paired import CURRENT_RPM,NEXT_RPM
from trial import *
OLD='a747e1847e1dd53927449e1da77b23319507a80ea411ea26202454419a46b0a4'
def assemble_current(d,out):
    old=d.parent/'adaptation-rc1-20261218/output/adaptation-marble-dsme-temperature-0.1-1.aarch64.rpm'
    verified(old,OLD)
    payload={'base.rpm':old}
    for name,h in [('phone.rpm',CURRENT_RPM),('hadk2.rpm',NEXT_RPM)]:
        need(verified(d/'pack1'/name,h)==verified(d/'pack2'/name,h),name)
        payload[name]=d/'pack1'/name
    p=out/'current-root.sh'
    p.write_bytes((here/'current-root.sh').read_bytes())
    subprocess.run(['sh','-n',p],check=True)
    payload[p.name]=p
    receipt=out/'receipt';receipt.write_text(''.join(build.digest(p)+'  '+k+'\n' for k,p in sorted(payload.items())))
    cmd=(here/'current.sh').read_text().replace('PIN  receipt',build.digest(receipt)+'  receipt')
    (out/'current.sh').write_text(cmd)
    subprocess.run(['sh','-n'],text=True,input=cmd,check=True)
    payload['receipt']=receipt
    return cmd,payload
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(len(sys.argv)==4 and d.name=='power-session-20261219' and os.getuid()!=0 and re.fullmatch('current[0-9]+',sys.argv[2]),'DIR currentN BINDING')
    with Path(build.__file__).open('rb') as f:
        fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/sys.argv[2];out.mkdir()
        cmd,parts=assemble_current(d,out)
        argv=build.transport(Path(sys.argv[3]))+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','3','85','taskset','-c','0','nice','-n','19','sh','-c',cmd])]
        r=build.send_paced(argv,parts,out)
        txt=(r.stdout+r.stderr).decode(errors='replace')+f'phone_exit={r.returncode}\n'
        (out/'trial.log').write_text(txt)
        print(txt[-2150:])
        sys.exit(r.returncode)
