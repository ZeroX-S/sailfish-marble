"""Recreate deduplicated comparison inputs from their predecessors in a scratch tree."""
from pathlib import Path
import tempfile,os,json,sys,runpy,contextlib
first=runpy.run_path(str(Path(__file__).with_name('first-image.py')))
v=first['volatile']
F,U=v.F,v.U
need=first['need']
@contextlib.contextmanager
def restore(d):
    need(d.name=='halium-loops-20261219' and d.resolve()==d and d.stat().st_mode&0o077==0,'test tree')
    old=v.original(d)/'usb2'
    i=first['validate'](d)
    earlier=(d/'storage10/storage-init').read_bytes()
    need(v.sha(earlier)==first['SOURCE'],'prior init')
    with tempfile.TemporaryDirectory(prefix='.rebuilt-pair-',dir=d) as td:
        out=Path(td)
        a=out/'usb2'
        b=out/'ram2'
        a.mkdir();b.mkdir()
        restored=v.usb['image'](old/F,old/U,a,(v.FIT,v.OUT),v.RD,v.INIT,earlier)
        final=v.usb['image'](a/F,a/U,b,(first['BASE_FIT'],first['BASE_USB']),first['BASE_RD'],first['SOURCE'],i)
        for label,result in [('usb2',restored),('ram2',final)]:
            original=d/label
            need(original.resolve()==original and original.is_dir(),'reference')
            need(result==json.loads((original/'record.json').read_bytes()),label+' report')
            for name in (F,U):
                path=out/label/name
                need(path.is_file() and not path.is_symlink(),'new file')
                path.chmod(0o600)
                if os.path.lexists(original/name):
                    need(v.same(original/name,path)==result['transport']['fit_sha' if name==F else 'transport_sha'],'archived content')
            (out/label/'record.json').write_bytes((original/'record.json').read_bytes())
        yield a,b
    need(not out.exists(),'scratch retained')
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    with restore(d) as (a,b):
        name=sys.argv[2]
        need(name in ('first','storage'),'choose the archived record')
        result=first['verify'](d,b) if name=='first' else v.restore(d,a)
        print(json.dumps(result,indent=2,sort_keys=True))
