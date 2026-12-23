#!/usr/bin/env python3
"""One C translation unit, on the same bounded SFOS CPU-0 tmpfs builder."""
from pathlib import Path
import fcntl,os,re,sys
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'events'))
import build
from headers import check
def run(d,slot,binding):
    check(re.fullmatch(r'client[0-9]+',slot),'work directory')
    command=build.transport(binding)
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/slot
        out.mkdir()
        build.names=['als-session']
        ext,inner=build.scripts()
        inner=inner.replace(' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.25')
        tools=build.inputs(d.parent/'sensor-events-20261219',True)
        path=out/'als-session.c'
        path.write_bytes((here/path.name).read_bytes())
        tools['source/'+path.name]=path
        build.submit(command,out,tools,ext,inner,here/'compile-client.sh')
if __name__=='__main__':
    os.umask(0o077)
    check(len(sys.argv)==5 and sys.argv[1]=='--single-client','--single-client DIR clientN BINDING')
    run(Path(sys.argv[2]).resolve(),sys.argv[3],Path(sys.argv[4]))
