#!/usr/bin/env python3
"""Run only the standalone hook functions in the private view, never PID 1 init."""
from stage import *
from build import tool
import shlex,fcntl
def script(d):
    items={f:d/'staged'/f for f in ['busybox','reader','hooks','charge','unit','init.preview']}
    items.update({k:here/k for k in ['lab.sh','view.sh']})
    need(sha(items['busybox'].read_bytes())==BB and sha(items['reader'].read_bytes())==APP,'payload')
    need(items['hooks'].read_text()==hook() and items['init.preview'].read_bytes()==render(d),'bootstrap')
    need(items['charge'].read_bytes()==(here.parent/'charge/charge-policy.sh').read_bytes(),'charge')
    need(items['unit'].read_bytes()==(here/'bridge.service').read_bytes(),'unit')
    manifest=''.join(sha(f.read_bytes())+'  '+key+'\n' for key,f in sorted(items.items())).encode()
    cmd=(here/'invoke.sh').read_text().replace('MANIFEST_PIN',sha(manifest))
    for text in [cmd,*(items[k].read_text() for k in ['lab.sh','view.sh','hooks'])]:
        subprocess.run(['sh','-n'],input=text,text=True,timeout=3,check=True)
    return cmd,items,manifest
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(os.getuid()!=0 and d.name=='early-log-20261219' and len(sys.argv)==5 and
        sys.argv[1]=='--test-private' and re.fullmatch('view[0-9]+',sys.argv[3]),'--test-private DIR viewN binding')
    m=tool()
    with Path(m.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        cmd,items,manifest=script(d)
        folder=d/sys.argv[3];folder.mkdir()
        (folder/'invoke.sh').write_text(cmd)
        (folder/'SHA256SUMS').write_bytes(manifest)
        items['SHA256SUMS']=folder/'SHA256SUMS'
        for k in ('lab.sh','view.sh'):(folder/k).write_bytes(items[k].read_bytes())
        proc=m.send_paced(m.transport(Path(sys.argv[4]))+[shlex.join(['sh','-c',cmd])],items,folder)
        log=(proc.stdout+proc.stderr).decode(errors='replace')+'exit='+str(proc.returncode)+'\n'
        (folder/'run.log').write_text(log)
        print(log)
        need(not proc.returncode,'lab failed')
