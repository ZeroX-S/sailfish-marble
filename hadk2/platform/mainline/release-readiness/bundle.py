"""Package only the tested seven current RPMs. Archive contents are deterministic."""
import hashlib,io,tarfile,sys
from pathlib import Path
here=Path(__file__).resolve().parent
root=Path(sys.argv[1]).resolve()
manifest=here/'rc1-rpms.sha256'
packages=[root.parent/'hadk-after11-20261218/output2',root/'output',root/'als/output',root/'video/r2']
def add(t,name,source):
    data=source.read_bytes()
    info=tarfile.TarInfo(name)
    info.size=len(data)
    info.mode=0o644
    info.mtime=0
    t.addfile(info,io.BytesIO(data))
def create():
    buf=io.BytesIO()
    with tarfile.open(fileobj=buf,mode='w',format=tarfile.USTAR_FORMAT) as t:
        lines=manifest.read_text().splitlines()
        if len(lines)!=7: raise ValueError('manifest package count')
        add(t,manifest.name,manifest)
        names=set()
        for line in lines:
            checksum,name=line.split()
            if not name.endswith('.rpm') or name in names or Path(name).name!=name: raise ValueError(name)
            names.add(name)
            source,=[d/name for d in packages if (d/name).is_file()]
            if hashlib.sha256(source.read_bytes()).hexdigest()!=checksum: raise ValueError(name)
            add(t,name,source)
    return buf.getvalue()
data=create()
out=root/'marble-sfos-5.3.0.26-rc1-delta.tar'
if out.exists() and out.read_bytes()!=data: sys.exit('bundle changed; choose a fresh directory')
out.write_bytes(data)
print(hashlib.sha256(data).hexdigest(),out.name,sep='  ')
