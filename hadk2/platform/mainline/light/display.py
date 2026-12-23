"""Build a board-only display module from the exact SFOS MCE release."""
from live import *
import difflib,fcntl
src=here.parent/'release-readiness/als/events'
sys.path.insert(0,str(src))
import build
from headers import digest
def apply(d):
    base=d.parent/'adaptation-rc1-20261218/ref/mce-1.122.7/modules/display.c'
    need(digest(base)=='f9b2565697c2635e69f8ec70780a9c82e40fb8149332b640ccc7b23ba3ed468a','display')
    s=base.read_text()
    new=rep(s,'/** Execute one state machine step',(here/'prime.c').read_text()+'/** Execute one state machine step')
    new=rep(new,'''            if( mdy_brightness_level_active <= 0 ) {
                int level = mdy_brightness_level_cached;''','''            if( mdy_brightness_level_active <= 0 && !mdy_marble_defer_prime() ) {
                int level = mdy_brightness_level_cached;''')
    return s,new
def compile_one(d,slot,binding):
    need(d.name=='brightness-20261219' and re.fullmatch(r'display[0-9]+',slot) and os.getuid()!=0,'scope')
    old,new=apply(d)
    original=d.parent/'sensor-events-20261219'
    need(digest(src/'build.py')=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','runner')
    mf=original/'build14/inputs.sha256'
    need(digest(mf)=='08000a1f1b61a76d4f68ba9637bc0e9067c114e2539efdbdf0a6d4124025a9d5','MCE headers')
    with (src/'build.py').open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        build.names=['display.so']
        ext,inner=build.scripts()
        inner=inner.replace(' rm "$r/in.cpio"',' rm "$r/in.cpio"\n sleep 0.25')
        out=d/slot;out.mkdir()
        unit=out/'display.c';unit.write_text(new)
        (out/'display.patch').write_text(''.join(difflib.unified_diff(old.splitlines(True),new.splitlines(True),'a/modules/display.c','b/modules/display.c')))
        parts={'source/modules/display.c':unit}
        for row in mf.read_text().splitlines():
            pin,k=row.split('  ')
            if k.startswith('source/') and k.endswith(('.h','.inc')):
                p=original/'build14/mce-source'/k[7:]
            elif k.startswith('tools/'):
                p=original/'headers'/k[6:]
                if not p.is_file():p=d.parent/'usb-supply-20261219'/k
            else:continue
            need(not p.is_symlink() and digest(p)==pin,k)
            parts[k]=p
        build.submit(build.transport(binding),out,parts,ext,inner,here/'display-build.sh')
if __name__=='__main__':
    os.umask(0o077)
    compile_one(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
