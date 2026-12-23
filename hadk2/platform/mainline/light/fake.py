from display import *
def go(d,slot,binding):
    need(os.getuid()!=0 and d.name=='brightness-20261219' and re.fullmatch('fixture[0-9]+',slot),'scope')
    with (src/'build.py').open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/slot;out.mkdir()
        build.names=['virtual-ui','virtual-state.so']
        ext,inner=build.scripts()
        inner=inner.replace(' rm "$r/in.cpio"',' rm "$r/in.cpio"\n sleep 0.25')
        parts=build.inputs(d.parent/'sensor-events-20261219',True)
        for k in ('datapipe.h','mce.h','musl-compatibility.h'):
            path=d.parent/'adaptation-rc1-20261218/ref/mce-1.122.7'/k
            need(digest(path)+'  source/'+k in (d/'observer1/inputs.sha256').read_text().splitlines(),k)
            parts['source/'+k]=path
        (out/'fake-ui.c').write_bytes((here/'fake-ui.c').read_bytes())
        parts['source/fake-ui.c']=out/'fake-ui.c'
        build.submit(build.transport(binding),out,parts,ext,inner,here/'fake-build.sh')
if __name__=='__main__':
    os.umask(0o077)
    go(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
