"""Compile a single, non-presenting ARM64 application. No host compiler or service changes."""
from pathlib import Path
import os,sys,fcntl,re
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'idle'))
from region import gpu,nt,code
def source(d):
    original=code()
    nt.check(original==(d.parent/'live-graphics-20261219/region1/wayland.c').read_text(),'prior client')
    hdr=d.parent/'strict-halium/inputs/qualcomm-kgsl/include/uapi/linux/msm_kgsl.h'
    nt.check(nt.digest(hdr)=='7958b76a8f1e0e6eac09696e9c5995f08be41b346d1bff8d0622fb9445be7b67','KGSL')
    extra=(here/'model.c').read_text()
    p=original.replace('int main(',extra+'\nint main(',1)
    p=p.replace('argc!=2','argc!=3')
    start=p.index('    mark("begin"')
    p=p[:start]+'''    if(strcmp(getenv("EGL_PLATFORM"),"null")||
       (strcmp(argv[2],"current")&&strcmp(argv[2],"board"))) return 26;
    int rc=present(!strcmp(argv[2],"board"));
    if(rc)return rc;
'''+p[start:]
    p=p[:p.index('    if(!strcmp(getenv("EGL_PLATFORM")')]+'''    if(strcmp(renderer,"Adreno (TM) 730")&&strcmp(renderer,"Adreno (TM) 725"))return 8;
'''+p[p.index('    printf("case='):]
    p=p.replace('    mark("terminated",0);\n    return 0;', '    mark("terminated",0);\n    return summary();')
    nt.check('return summary();' in p and 'surfaceless' in p and 'eglSwapBuffers' not in p,'client shape')
    return p
def build(d,n,binding):
    nt.check(d.name=='adreno-20261220' and re.fullmatch('build[0-9]+',n) and d.stat().st_mode&0o077==0,'folder')
    with Path(nt.build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        ext,inner=nt.scripts()
        items=nt.sources(d.parent/'graphics-client-20261219')
        for path,h in items.values():nt.check(not path.is_symlink() and nt.digest(path)==h,path)
        dest=d/n;dest.mkdir()
        target=dest/'wayland.c';target.write_text(source(d))
        files={k:path for k,(path,h) in items.items()}
        files['source/wayland.c']=target
        recipe=(gpu/'client/compile.sh').read_text()
        recipe=recipe.replace(' -o client\n',' -l:libhybris-common.so.1 -o client\n')
        recipe=recipe.replace('\nHASHES\n','\n8af4adb55ac16f733b34224475426e7dbe51cf3031516a1e85d45dd60a13fb61  /usr/lib64/libhybris-common.so.1\nHASHES\n')
        out=dest/'input.sh';out.write_text(recipe)
        nt.build.submit(nt.build.transport(binding),dest,files,ext,inner,out)
if __name__=='__main__':
    os.umask(0o077)
    build(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
