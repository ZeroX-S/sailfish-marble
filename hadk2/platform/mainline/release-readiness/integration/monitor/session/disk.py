#!/usr/bin/env python3
"""Verified current-ABI single RPM transaction. Never starts system services."""
from current import *
from paired import CURRENT_RPM
from pathlib import Path
PIN='a7168533042759546411fc3c138a526ad113a6a055c40edfa882faf366a8ce6c'
def inputs(d):
    verified(d/'verified.json','447cb8e8f6e0d8a33cb93da07705905c97db77eb4c552b693d4b4ed0526d461b')
    verified(d/'current1/trial.log','ce3bf1cc5b26d4cbfeb6da1c6c97c320ceef89e4457440d3901a9223ce9aa54e')
    verified(d/'observer-owners3-20261219-123942.log','f8cdb83ff8976ff22d4ca908dbb5225e518cafa993434c9a33560eede86405e6')
    verified(d/'observer-triggers-20261219-123952.log','6ff0946a82370d5960cf7348509b5596c359d2798acdbb76cdd896a4fd5853ba')
    verified(d/'observer-headers-20261219-124131.log','f05ecb13628906dee8c52b40037685fd064ac25d5025c6a1ec2368b8a009f9cf')
    p=d.parent/'adaptation-rc1-20261218/output/adaptation-marble-dsme-temperature-0.1-1.aarch64.rpm'
    verified(p,OLD)
    need(verified(d/'pack1/phone.rpm',CURRENT_RPM)==verified(d/'pack2/phone.rpm',CURRENT_RPM),'package copies')
    cmd=verified(here/'install.sh',PIN).decode()
    return cmd,{'base.rpm':p,'phone.rpm':d/'pack1/phone.rpm'}
def simulate(log):
    need(log.endswith('preflight=pass|candidate=one|paths=2|restart=0\ncleanup=0\nphone_exit=0\n') and log.startswith('action=check\n'),'dry run')
    need('error:' not in log and 'warning:' not in log and 'active=0' not in log,'warnings')
    need('android=1445\nsocket=27:5340\nadaptation-marble-native-aw88263s-0.1-11.aarch64\n' in log,'boot')
def main():
    os.umask(0o077)
    need(len(sys.argv) in (4,5),'OUT diskN binding [check|install-unloaded|rollback-unloaded]')
    d=Path(sys.argv[1]).resolve()
    mode=sys.argv[4] if len(sys.argv)==5 else 'check'
    need(mode in ('check','install-unloaded','rollback-unloaded'),'action')
    need(os.getuid()!=0 and d.name=='power-session-20261219' and re.fullmatch('disk[0-9]+',sys.argv[2]),'output')
    if mode=='install-unloaded':simulate((d/'disk1/trial.log').read_text())
    with Path(build.__file__).open('rb') as f:
        fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
        cmd,parts=inputs(d)
        out=d/sys.argv[2];out.mkdir()
        subprocess.run(['sh','-n'],text=True,input=cmd,check=True)
        argv=build.transport(Path(sys.argv[3]))+[shlex.join(['taskset','-c','0','nice','-n','19','sh','-c',cmd,'observer-update',mode])]
        r=build.send_paced(argv,parts,out)
        t=(r.stdout+r.stderr).decode(errors='replace')+'phone_exit='+str(r.returncode)+'\n'
        (out/'trial.log').write_text(t);print(t)
        if mode=='check':simulate(t)
        return r.returncode
if __name__=='__main__':sys.exit(main())
