"""Build one short SensorFW proximity subscriber with the existing CPU0 builder."""
import os,sys,fcntl,re
from pathlib import Path
here=Path(__file__).resolve().parent
als=here.parent/'release-readiness/als'
sys.path.insert(0,str(als/'events'))
import build
def source():
    text=(als/'binder/als-session.c').read_text().replace('ALS client','proximity client').replace('alssensor','proximitysensor').replace('local.ALSSensor','local.ProximitySensor')
    text=text.replace('"lux"','"proximity"').replace('lux=','distance=').replace('client=als','client=proximity')
    # Only the D-Bus method has the stable (tu) interface. Drain but do not
    # cast a socket ProximityData blob to the unrelated ALS sample format.
    text=text[:text.index('            uint32_t count=0;')]+'''            char input[256];
            ssize_t bytes=recv(fd,input,sizeof input,0);
            if (bytes<=0 || ++frames>64) return FALSE;
            printf("packet=%u|bytes=%zd\\n",frames,bytes);
'''+text[text.index('        }\n        if (!cache(i+1))'):]
    return text.replace('frames=%u','reads=%u')
def main(d,tag,binding):
    if d.name!='live-graphics-20261219' or not re.fullmatch(r'prox[0-9]+',tag):raise ValueError('output')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/tag
        out.mkdir()
        build.names=['proximity-session']
        ext,inner=build.scripts()
        inner=inner.replace(' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.25')
        parts=build.inputs(d.parent/'sensor-events-20261219',True)
        src=out/'proximity-session.c'
        src.write_text(source())
        parts['source/'+src.name]=src
        recipe=out/'recipe.sh'
        recipe.write_text((als/'binder/compile-client.sh').read_text().replace('als-session','proximity-session').replace('one-als','one-proximity'))
        build.submit(build.transport(binding),out,parts,ext,inner,recipe)
if __name__=='__main__':
    os.umask(0o077)
    main(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
