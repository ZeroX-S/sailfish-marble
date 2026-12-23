"""A single serial C build on the device. No host compiler."""
import sys,os,fcntl,re
from pathlib import Path
local=Path(__file__).resolve().parent
gpu=local.parent/'release-readiness/graphics'
sys.path.insert(0,str(gpu/'client'))
import native as nt
def code():
    text=(gpu/'frames.c').read_text()
    text=text[:text.index('static int pixel_mode')]+(local/'region.c').read_text()+text[text.index('int main('):]
    a=text.index('    int ',text.index('int main'))
    b=text.index('    mark("begin"')
    text=text[:a]+'''    const struct job *j=NULL;
    for (size_t i=0; i<sizeof jobs/sizeof jobs[0]; ++i) {
        if(!strcmp(argv[1],jobs[i].key))j=&jobs[i];
    }
    if(!j)return 3;
'''+text[b:]
    text=text.replace('EGL_ALPHA_SIZE,8,EGL_NONE','EGL_ALPHA_SIZE,8,EGL_DEPTH_SIZE,j->depth?24:0,EGL_STENCIL_SIZE,j->depth?8:0,EGL_NONE')
    text=text.replace('EGL_WIDTH,8,EGL_HEIGHT,8','EGL_WIDTH,j->w,EGL_HEIGHT,j->h')
    text=text[:text.index('    delay(150);')]+'''    EGLint width=0,height=0,z=0,stencil=0;
    eglQuerySurface(disp,surf,EGL_WIDTH,&width);eglQuerySurface(disp,surf,EGL_HEIGHT,&height);
    eglGetConfigAttrib(disp,config,EGL_DEPTH_SIZE,&z);eglGetConfigAttrib(disp,config,EGL_STENCIL_SIZE,&stencil);
    if(width!=j->w||height!=j->h)return 21;
    printf("region=%dx%d|depth=%d|stencil=%d|triangle=%d\\n",width,height,z,stencil,j->draw);
    GLuint program=j->draw?make_program():0;
    delay(80);
    for(int i=1;i<=2;i++){
        int ret=span(width,height,i,program);
        if(ret)return ret;
        delay(60);
    }
    if(program)glDeleteProgram(program);
'''+text[text.index('    mark("destroy"'):]
    return text
def build(d,n,binding):
    nt.check(d.name=='live-graphics-20261219' and re.fullmatch(r'region[0-9]+',n),'folder')
    with Path(nt.build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        ext,inner=nt.scripts()
        items=nt.sources(d.parent/'graphics-client-20261219')
        for path,h in items.values():nt.check(not path.is_symlink() and nt.digest(path)==h,path)
        dest=d/n;dest.mkdir()
        target=dest/'wayland.c';target.write_text(code())
        files={k:path for k,(path,h) in items.items()}
        files['source/wayland.c']=target
        nt.build.submit(nt.build.transport(binding),dest,files,ext,inner,gpu/'client/compile.sh')
if __name__=='__main__':
    os.umask(0o077)
    if sys.argv[1:]==['--show']:print(code())
    else:build(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
