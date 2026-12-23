#!/usr/bin/env python3
"""Compile the private compositor/keyboard fixture, not the application."""
from server import *
XKB='libxkbcommon-devel-1.3.1+git1-1.6.9.jolla.aarch64.rpm'
XKB_SHA='9468d0e58420f67395b4679f3b025fce6847333234b5ab77852aca61b2ad4b01'
def generate(d):
    old=code(d).decode()
    check(digest(d/'v3-1/private.c')=='5a25571763e31dcde898789c5333291d57f4cb59483781f6ac1abfb47c8f20a3' and old==(d/'v3-1/private.c').read_text(),'v3 source')
    s=old[:old.index('static int qt_mode,')]
    s+=old[old.index('static unsigned damage_requests,'):old.index('static const int (*dims)')]
    s+=old[old.index('static int frames,'):old.index('static void receive(')]
    s=s.replace('static unsigned long long samples;\n','')
    s+='static void receive(struct wl_resource *surface,struct wl_resource *r);\n'
    s+=old[old.index('static void commit('):old.index('static void launch_qt(')]
    s=replace(s,'receive(pending);','receive(r,pending);')
    s=replace(s,'wl_callback_send_done(notify[i],frames*16u);','wl_callback_send_done(notify[i],tick_ms());')
    s=replace(s,'static void commit(', 'static uint32_t tick_ms(void);\nstatic void commit(')
    s=replace(s,'static void toplevel(',(here/'roles.inc').read_text()+'static void toplevel(')
    s=replace(s,'.set_toplevel=toplevel,','.set_transient=transient,.move=move_request,.resize=resize_request,.set_popup=popup_request,.set_toplevel=toplevel,')
    s=replace(s,'&shell_ops,NULL,NULL','&shell_ops,surf,NULL')
    s=replace(s,'(void)o;wl_shell_surface_send_configure','(void)o;fullscreen_count++;wl_shell_surface_send_configure')
    s+=(here/'calculator.inc').read_text()+'\nint main(int argc,char **argv){return run_calculator(argc,argv);}\n'
    check('wl_display_connect(' not in s and 'socketpair(' in s and 'getenv("WAYLAND_DISPLAY")' in s,'private server')
    return s.encode()
def params_for(d):
    parts=sources(d)
    parts.pop('source/wayland.c')
    xml=d.parent/'signatures-20261219/jolla.primary.xml.gz'
    pkgs=[item for item in ET.fromstring(gzip.decompress(xml.read_bytes())) if item[0].text=='libxkbcommon-devel']
    check(len(pkgs)==1 and pkgs[0].find('{*}location').attrib['href']=='oss/aarch64/'+XKB and pkgs[0].find('{*}checksum').text==XKB_SHA==digest(d/XKB),'xkb library')
    parts['tools/'+XKB]=(d/XKB,XKB_SHA)
    s=(here/'compile.sh').read_text()
    s=replace(s,'build=client','build=calc-server')
    s=s[:s.index(' -l:libwayland-client.so.0')].replace('wayland.c','calculator.c')
    s+=''' -DWL_EGL_PLATFORM=1 -l:libwayland-server.so.0 -l:libxkbcommon.so.0 -o calc-server
readelf -h calc-server |grep 'Machine:.*AArch64'
readelf -d calc-server |grep NEEDED
readelf -Ws calc-server > symbols
if grep -E 'wl_display_connect|libwayland-client|uinput|evdev' symbols;then exit 45;fi
echo 'server=calculator-lab|no_external_client=1'
'''
    return parts,generate(d),s
def focus_source(d,base):
    check(digest(d/'calc-build2/calculator.c')=='cbf850e65df9c9a94ee79fb3b00cd89bf17940fbbe192317d7af45d44e9d5f6b','calculator base')
    check((d/'calc-build2/calculator.c').read_bytes()==base,'known successful server')
    text=base.decode()
    cut=text.index('static int advance(')
    end=text.index('static void receive(',cut)
    text=text[:cut]+(here/'focus.inc').read_text()+'\n'+text[end:]
    text=replace(text,'    }else if(releases<4)', '    }else if(w==456 && h==730){observe_cover(b,stride,format);}else if(releases<4)')
    text=replace(text,'alarm(14);','alarm(16);')
    text=replace(text,"argv[1][0]<='3'","argv[1][0]<='1'")
    return text.encode()
if __name__=='__main__':
    d=Path(sys.argv[2]).resolve()
    os.umask(0o077)
    check(len(sys.argv)==5 and not os.getuid()==0 and d.name=='graphics-client-20261219' and
          re.fullmatch('calc-build[0-9]+',sys.argv[3]) and sys.argv[1] in ('--private','--focus'),'--private DIR calc-buildN binding')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        parts,c,recipe=params_for(d)
        if sys.argv[1]=='--focus':c=focus_source(d,c)
        for path,pin in parts.values():check(digest(path)==pin,path)
        out=d/sys.argv[3];out.mkdir()
        (out/'calculator.c').write_bytes(c)
        (out/'recipe.sh').write_text(recipe)
        files={k:path for k,(path,h) in parts.items()}
        files['source/calculator.c']=out/'calculator.c'
        ext,inner=scripts()
        build.names=['calc-server']
        ext=replace(ext,'for file in client;do','for file in calc-server;do')
        inner=replace(inner,'cp "$t/build/client" .','cp "$t/build/calc-server" .')
        build.submit(build.transport(Path(sys.argv[4])),out,files,ext,inner,out/'recipe.sh')
