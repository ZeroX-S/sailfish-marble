"""Single non-production observer build for the phone's measured setting."""
from pathlib import Path
import sys,fcntl,os,re
here=Path(__file__).resolve().parent
src=here.parent/'release-readiness/als/events'
sys.path.insert(0,str(src))
import build
from headers import check,digest
def go(d,slot,binding):
    check(os.getuid()!=0 and d.name=='brightness-20261219' and re.fullmatch('observer[0-9]+',slot),'scope')
    check(digest(src/'light-policy.c')=='a852d4784895201a10e9c9f09f3697c29707d7de504349028b120d3682c61b1e','source')
    check(digest(src/'build.py')=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','builder')
    with (src/'build.py').open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        d0=d.parent/'sensor-events-20261219'
        out=d/slot;out.mkdir()
        build.names=['marble-light-check.so']
        ext,inner=build.scripts()
        inner=inner.replace(' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.25')
        parts=build.inputs(d0,True)
        for k in ('datapipe.h','mce.h','musl-compatibility.h'):
            path=d.parent/'adaptation-rc1-20261218/ref/mce-1.122.7'/k
            check(digest(path)+'  source/'+k in (d0/'build9/inputs.sha256').read_text().splitlines(),k)
            parts['source/'+k]=path
        observer=out/'light-policy.c'
        s=(src/'light-policy.c').read_text()
        check(s.count('GINT_TO_POINTER(50)')==s.count('setting=50')==1,'setting')
        observer.write_text(s.replace('GINT_TO_POINTER(50)','GINT_TO_POINTER(95)').replace('setting=50','setting=95'))
        parts['source/light-policy.c']=observer
        build.submit(build.transport(binding),out,parts,ext,inner,src/'policy-build.sh')
if __name__=='__main__':
    os.umask(0o077)
    go(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
