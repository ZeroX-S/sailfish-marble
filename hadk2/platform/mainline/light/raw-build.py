from display import *
def parts(d):
    pair=d.parent/'adaptation-rc1-20261218/als/pair'
    need(digest(pair/'ssc.sha256')=='c635c247cf9c7190825457775bbccc598a55e83439381723be83d3c27ffded3a','libraries')
    result={}
    for row in (pair/'ssc.sha256').read_text().splitlines():
        h,k=row.split()
        if not k.startswith('lib/'):continue
        need(digest(pair/k)==h,k)
        result[k]=pair/k
    return result
def build_raw(d,slot,binding):
    need(d.name=='brightness-20261219' and re.fullmatch('raw[0-9]+',slot) and os.getuid()!=0,'scope')
    with (src/'build.py').open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        root=d.parent/'sensor-events-20261219'
        out=d/slot;out.mkdir()
        build.names=['light-fields']
        ext,inner=build.scripts()
        inner=inner.replace(' rm "$r/in.cpio"',' rm "$r/in.cpio"\n sleep 0.25')
        items=build.inputs(root,True)
        items.update({'source/'+k:path for k,path in parts(d).items()})
        for f in ('libssc-sensor.h','libssc-sensor-light.h'):
            p=d.parent.parent/'marble/native-peripherals/libssc/src'/f
            need(digest(p)+'  source/'+f in (root/'build8/inputs.sha256').read_text().splitlines(),f)
            items['source/'+f]=p
        (out/'raw.c').write_bytes((here/'raw.c').read_bytes())
        items['source/raw.c']=out/'raw.c'
        command=(here/'fake-build.sh').read_text().split('compile -fPIE')[0].replace('fake-ui.c','raw.c')
        command+='compile -fPIE -pie -Llib -Wl,-rpath-link,/build/lib -o light-fields -l:libssc.so.1\n'
        command=command.replace('-o light-fields -l:libssc.so.1','-o light-fields').replace('"$@" raw.c','"$@" raw.c -l:libssc.so.1')
        path=out/'recipe.sh';path.write_text(command)
        build.submit(build.transport(binding),out,items,ext,inner,path)
if __name__=='__main__':
    os.umask(0o077)
    build_raw(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
