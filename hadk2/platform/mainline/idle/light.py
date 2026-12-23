"""Apply the measured std19 light package, using a throttled single transaction."""
from derive import *
import json,fcntl
def go(d,n,mode,binding):
    require(d.name=='live-graphics-20261219' and re.fullmatch(r'als[0-9]+',n) and os.getuid()!=0,'scope')
    require(mode in ('verify','upgrade','downgrade'),'mode')
    w=d.parent
    pkg=w/'sensor-events-20261219'
    sys.path.insert(0,str(here.parent/'release-readiness/als/events'))
    import build,policy_trial
    require(build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','helper')
    data=policy_trial.verify_files(pkg)
    info=json.loads((pkg/'verified-policy.json').read_text())
    require(info['private_rpm_upgrades_and_downgrades']==3 and info['build']['dt2w_cases']==12 and info['audio']==11,'private proof')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/n;out.mkdir()
        files={}
        for k,src in [('current.rpm','current.rpm'),('old.rpm','previous.rpm')]:
            files[k]=out/k;files[k].write_bytes(data[src])
        cmd=(here/'light-live.sh').read_text().replace('mode=ACTION','mode='+mode)
        subprocess.run(['sh','-n'],input=cmd.encode(),check=True)
        (out/'run.sh').write_text(cmd)
        proc=build.send_paced(build.transport(binding)+[shlex.join(['sh','-c',cmd])],files,out)
        raw=(proc.stdout+proc.stderr).decode()+'exit='+str(proc.returncode)+'\n'
        (out/'run.log').write_text(raw)
        print(raw)
        return proc.returncode
if __name__=='__main__':
    os.umask(0o077)
    sys.exit(go(Path(sys.argv[1]).resolve(),sys.argv[2],sys.argv[3],Path(sys.argv[4])))
