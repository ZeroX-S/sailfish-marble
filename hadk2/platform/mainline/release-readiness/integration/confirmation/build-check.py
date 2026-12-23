#!/usr/bin/env python3
"""One short compile. Reuse the existing private CPU-0 environment."""
from pathlib import Path
import fcntl,os,re,sys,hashlib
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parents[1]/'als/events'))
import build
from headers import check,digest

def source(d):
    check(digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','known assembly')
    build.names=['condition']
    ext,inner=build.scripts()
    inner=inner.replace(' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.5')
    inner=inner.replace('cp -R source/.','mkdir "$t/usr/lib/systemd"\ncp /usr/lib/systemd/libsystemd-shared-238.so "$t/usr/lib/systemd/"\ncp -R source/.')
    inner=inner.replace('size=448m','size=288m')
    available=build.inputs(d.parent/'sensor-events-20261219',True)
    parts={p:f for p,f in available.items() if re.match(r'tools/(binutils|cpp|gcc|glibc-(devel|headers)|gmp|libgomp|libxcrypt-devel|linux-glibc-devel|mpc|mpfr)-',p)}
    check(len(parts)==11,'minimal toolchain')
    parts['source/condition.c']=here/'condition.c'
    return parts,ext,inner
if __name__=='__main__':
    os.umask(0o077)
    check(len(sys.argv)==5 and sys.argv[1]=='--compile' and re.fullmatch('build[0-9]+',sys.argv[3]),'--compile DIR buildN binding')
    d=Path(sys.argv[2]).resolve()
    check(d.name=='confirmation-20261219','evidence directory')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        cmd=build.transport(Path(sys.argv[4]))
        out=d/sys.argv[3];out.mkdir()
        parts,ext,inner=source(d)
        build.submit(cmd,out,parts,ext,inner,here/'compile.sh')
