#!/usr/bin/env python3
"""Recreate the measured core protocol versions; no connection to Lipstick.
Old v4 test artifacts stay pinned. Use this server for new Mesa revisions.
"""
from trial import *
CONTROL='a02c9b8806a6660a81ce7dda7b3273c37cd52fdf9dedaf0b1c306583125ee639'
REG='registry=ready|compositor=3|output=2|shm=2|shell=1|android_wlegl=2|dmabuf=0'
GEOMETRY='output=1080x2400|refresh_mhz=120000|scale=1|done=1|shm_formats=15|mask=3'
LAUNCHERS={'qt-window':'e215841d42150e5fca061972eb62207f696f0a170e58c77e239395da5d6cb2c0',
           'alpha-window':'97f08b8e8bad558fe6111df269e63e91267fa25f602d160847dfda6ac8b821c0'}
def read(f,pin):
    check(digest(f)==pin,f)
    return f.read_text()
def code(d):
    ref=read(d/'wl-ctrl1-20261219-104956.log',CONTROL)
    check(REG in ref.splitlines() and GEOMETRY in ref.splitlines(),'wrong version or geometry')
    src=read(BASE/'wayland-test.c','814c022f352e87ad5d9a36bf4835c2acb98ce16bf022235f70507a61bac7a576')
    qt=read(BASE/'qt-server.inc','02274d6f1f761ad383cbce4ef29064d4168a050ea5992d50cdc29a04a7f52507')
    qt=replace(qt,'1080,2400,60000','1080,2400,120000')
    qt=replace(qt,'static void render(int fd)','static void launch_qt(int fd)')
    qt=replace(qt,'    execl("./qt-window","qt-window",(char*)NULL);',
        '''    if (alpha_mode) execl("./alpha-window","alpha-window",(char *)NULL);
    else execl("./qt-window","qt-window",(char *)NULL);''')
    a=src.index('#ifdef QT_CLIENT');b=src.index('#define N ',a)
    qt_dims,egl_dims=src[a:b].split('#else')
    pre='''static int qt_mode,alpha_mode;
static unsigned damage_requests, damage_buffer_requests, allocated_surfaces;
static int bound_version;
static const int (*dims)[2];
'''
    src=src[:a]+pre+qt_dims.replace('#ifdef QT_CLIENT\n','').replace('dims[]','qml_dims[]')+egl_dims.replace('#endif\n','').replace('dims[]','egl_dims[]')+src[b:]
    src=replace(src,'#define N ((int)(sizeof(dims)/sizeof(*dims)))','#define N 8')
    src=replace(src,'{ (void)c;(void)r;(void)x;(void)y;(void)w;(void)h; }','''{
    (void)c;(void)x;(void)y;
    CHECK(w>0 && h>0);
    if(!strcmp(wl_resource_get_class(r),"wl_surface"))damage_requests++;
}
static void buffer_damage(struct wl_client*c,struct wl_resource*r,int32_t x,int32_t y,int32_t w,int32_t h)
{
    CHECK(wl_resource_get_version(r)>=4);
    ++damage_buffer_requests;
    damage(c,r,x,y,w,h);
}''')
    src=replace(src,'.damage_buffer=damage','.damage_buffer=buffer_damage')
    src=replace(src,'    CHECK(r);wl_resource_set_implementation(r,&surface_hooks,NULL,NULL);',
        '''    CHECK(r);
    bound_version=wl_resource_get_version(r);
    CHECK(bound_version>=1 && bound_version<=3);
    ++allocated_surfaces;
    wl_resource_set_implementation(r,&surface_hooks,NULL,NULL);''')
    src=replace(src,'CHECK(format==WL_SHM_FORMAT_XRGB8888||format==WL_SHM_FORMAT_ARGB8888);',
       'CHECK(format==WL_SHM_FORMAT_ARGB8888||(!alpha_mode && format==WL_SHM_FORMAT_XRGB8888));')
    src=replace(src,'''            if(p[0]!=want[2]||p[1]!=want[1]||p[2]!=want[0]||
               (format==WL_SHM_FORMAT_ARGB8888&&p[3]!=255)) errors++;''',
       '''            const int levels[]={0,64,128,255};
            int alpha=alpha_mode?levels[(index_for(x,y,w,h)+frames/2)%4]:255;
            int tolerance=alpha==0||alpha==255?0:1;
            int coverage=format==WL_SHM_FORMAT_ARGB8888?p[3]:255;
            if(abs(coverage-alpha)>tolerance ||
               p[0]!=(want[2]?coverage:0)||p[1]!=(want[1]?coverage:0)||
               p[2]!=(want[0]?coverage:0)) errors++;''')
    src=replace(src,'#ifdef QT_CLIENT\n#include "qt-server.inc"\n#else\n',qt+'\n')
    src=replace(src,'CHECK(version>=4);','CHECK(version>=3);')
    src=replace(src,'&wl_compositor_interface,4);','&wl_compositor_interface,version<4?version:4);')
    src=replace(src,'#endif\nint main(void)\n{','''int main(int argc,char **argv)
{
    CHECK(argc==2);
    alpha_mode=!strcmp(argv[1],"alpha");
    qt_mode=alpha_mode||!strcmp(argv[1],"opaque");
    CHECK(qt_mode||!strcmp(argv[1],"egl"));
    dims=qt_mode?qml_dims:egl_dims;
    CHECK(access("/run/display/wayland-0",F_OK)!=0);''')
    src=replace(src,'close(sockets[0]);render(sockets[1]);','close(sockets[0]);if(qt_mode)launch_qt(sockets[1]);else render(sockets[1]);')
    src=replace(src,'&wl_compositor_interface,4,NULL,bind_core','&wl_compositor_interface,3,NULL,bind_core')
    src=replace(src,'#ifdef QT_CLIENT\n    CHECK(wl_global_create(server,&wl_output_interface,2,NULL,bind_output));',
         '    CHECK(wl_global_create(server,&wl_output_interface,2,NULL,bind_output));')
    src=replace(src,'#endif\n    struct wl_client *client','    struct wl_client *client')
    src=replace(src,'    wl_display_destroy(server);',r'''    CHECK(callbacks==N && allocated_surfaces && damage_requests>=N && !damage_buffer_requests);
    printf("private_protocol=%s|offered=3|bound=%d|surfaces=%u|damage=%u|damage_buffer=%u|refresh_mhz=120000|host_socket=absent\n",
           argv[1],bound_version,allocated_surfaces,damage_requests,damage_buffer_requests);
    wl_display_destroy(server);''')
    check('QT_CLIENT' not in src and 'wl_display_connect(' not in src and 'wl_display_connect_to_fd(fd)' in src,'private scope')
    return src.encode()
def params(d):
    parts=sources(d)
    parts.pop('source/wayland.c')
    template=(here/'compile.sh').read_text()
    template=replace(template,'build=client','build=server-v3')
    template=replace(template,'wayland.c','private.c')
    template=replace(template,'-l:libwayland-client.so.0','-DWL_EGL_PLATFORM=1 -l:libwayland-server.so.0 -l:libwayland-egl.so.1 -l:libwayland-client.so.0')
    template=template[:template.index('readelf -Ws client')] +'''readelf -Ws client > symbols
grep -q 'wl_display_connect_to_fd' symbols
if grep -E 'wl_display_connect(@|$)' symbols;then exit 45;fi
echo 'server=private|transport=socketpair|external_connect=absent'
'''
    template=replace(template,'HASHES\ngcc -dumpfullversion','''2ebcff5ec9400ffe9d7585eb3a1e5dbe2307eff68c46b803c176eafa103ecfd1  /usr/lib64/libwayland-server.so.0
de9d85ed6f2b3e3a4b1744c2c2862e68da64649d5365aee14ab1014bea7af5c0  /usr/lib64/libwayland-egl.so.1
HASHES
gcc -dumpfullversion''')
    template=template.replace('client','v3server').replace('libwayland-v3server','libwayland-client')
    return parts,code(d),template
def run(d,binding,tag):
    check(re.fullmatch('v3-[0-9]+',tag) and d.name=='graphics-client-20261219','new directory')
    parts,c,recipe=params(d)
    out=d/tag;out.mkdir()
    for p,pin in parts.values():check(digest(p)==pin,p)
    files={k:p for k,(p,h) in parts.items()}
    (out/'private.c').write_bytes(c)
    files['source/private.c']=out/'private.c'
    (out/'recipe.sh').write_text(recipe)
    ext,inner=scripts()
    build.names=['v3server']
    ext=replace(ext,'for file in client;do','for file in v3server;do')
    inner=replace(inner,'cp "$t/build/client" .','cp "$t/build/v3server" .')
    build.submit(build.transport(binding),out,files,ext,inner,out/'recipe.sh')
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    if sys.argv[1]=='--preview':
        _,c,recipe=params(d)
        print(recipe)
        print(c.decode())
    else:
        check(os.getuid()!=0 and len(sys.argv)==5 and sys.argv[1]=='--build-v3','private build')
        with Path(build.__file__).open('rb') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            run(d,Path(sys.argv[4]),sys.argv[3])
