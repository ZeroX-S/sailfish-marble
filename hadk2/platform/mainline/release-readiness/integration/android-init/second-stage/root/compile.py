"""Build a single small, non-installed helper under the project's CPU and RAM limits."""
import fcntl,os,sys,re
from pathlib import Path
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parents[3]/'als/events'))
import build as builder
from headers import digest,check
def main(d,slot,binding):
    check(os.getuid()!=0 and d.name=='halium-loops-20261219' and re.fullmatch('tool[0-9]+',slot),'scope')
    api=Path(builder.__file__)
    check(digest(api)=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','builder')
    with api.open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/'root-session'/slot;out.mkdir()
        builder.names=['snapshot']
        ext,inner=builder.scripts()
        inner=inner.replace(' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.25')
        items=builder.inputs(d.parent/'sensor-events-20261219',True)
        (out/'scan.c').write_bytes((here/'scan.c').read_bytes())
        items['source/scan.c']=out/'scan.c'
        builder.submit(builder.transport(binding),out,items,ext,inner,here/'compile.sh')
if __name__=='__main__':
    os.umask(0o077)
    main(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
