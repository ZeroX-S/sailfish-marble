#!/usr/bin/env python3
"""One paced C build with headers matching the running Wayland library."""
import sys,os,re,fcntl,hashlib,gzip,xml.etree.ElementTree as ET
from pathlib import Path
here=Path(__file__).resolve().parent
light=here.parents[1]/'als/events'
sys.path.insert(0,str(light))
import build
from headers import check,digest
WL='wayland-devel-1.26.0+git1-1.10.2.jolla.aarch64.rpm'
WL_SHA='964cc664eee005d8aed64bc92881f0bcdc25b30077564b91d30862a08a311a14'
INCLUDE='hybris-closure-20261218/ref/libhybris-02f9f62678ba2902d5fc0a180e0526525cca0a3b/hybris/include'
HEADERS={
 'EGL/egl.h':'b7fc152de7981da4e36957a8c8d085075c7366c81bbd27e920880464b87b7f7c',
 'EGL/eglplatform.h':'18251014ccc070ba7cc8fdad2ac0ece439cce4cc6895feff66ab4198712b096c',
 'GLES2/gl2.h':'4ec1841c8c0d18d557096a5415adef3fe876078d1718011f1d46c0931347bbc9',
 'GLES2/gl2platform.h':'f5da0747540a50be5f44aad264aae45bdf157a192c40f17487dd9a2f99c71b6c',
 'KHR/khrplatform.h':'7b1e01aaa7ad8f6fc34b5c7bdf79ebf5189bb09e2c4d2e79fc5d350623d11e83'}
def sources(d):
    idx=d.parent/'signatures-20261219/jolla.primary.xml.gz'
    check(digest(idx)=='a68bdeef9400b429886e734227930b0de676c7d48490a01848490858ed703214','Jolla catalog')
    items=[item for item in ET.fromstring(gzip.decompress(idx.read_bytes())) if item[0].text=='wayland-devel']
    check(len(items)==1 and items[0].find('{*}location').attrib['href']=='oss/aarch64/'+WL,'headers')
    check(items[0].find('{*}checksum').text==WL_SHA==digest(d/WL),'Wayland source identity')
    parts={'tools/'+WL:(d/WL,WL_SHA)}
    original=d.parent/'confirmation-20261219/build1/inputs.sha256'
    check(digest(original)=='daf0c9b7ccb2d9be6c956f25c154c377e2d1d4e9d0f256b4b3d9dc8110e0bc2f','toolchain')
    for ln in original.read_text().splitlines():
        h,key=ln.split()
        if key.startswith('tools/'):parts[key]=(d.parent/'usb-supply-20261219'/key,h)
    check(len(parts)==12,'tool count')
    for k,h in HEADERS.items():
        path=d.parent/INCLUDE/k
        check(digest(path)==h,k)
        parts['source/include/'+k]=(path,h)
    code=here/'wayland.c'
    check(not re.search(r'\b(wl_surface_\w+|wl_compositor_create_surface|wl_shell_get_shell_surface|eglSwapBuffers|eglCreateWindowSurface|wl_seat_\w+)\s*\(',code.read_text()),'client must not present')
    parts['source/wayland.c']=(code,digest(code))
    return parts
def scripts():
    check(digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','builder')
    build.names=['client']
    ext,inner=build.scripts()
    inner=inner.replace('size=448m','size=288m').replace(' rm "$r/in.cpio"',' rm "$r/in.cpio"\n sleep 0.5')
    return ext,inner
if __name__=='__main__':
    os.umask(0o077)
    check(len(sys.argv)==5 and sys.argv[1]=='--build-client' and re.fullmatch('build[0-9]+',sys.argv[3]),'--build-client DIR buildN BINDING')
    d=Path(sys.argv[2]).resolve()
    check(os.getuid()!=0 and d.name=='graphics-client-20261219','private output')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        ext,inner=scripts()
        dest=d/sys.argv[3]
        items=sources(d)
        for path,h in items.values():check(not path.is_symlink() and digest(path)==h,path)
        dest.mkdir()
        target=dest/'wayland.c'
        target.write_bytes((here/'wayland.c').read_bytes())
        files={k:path for k,(path,h) in items.items()}
        files['source/wayland.c']=target
        build.submit(build.transport(Path(sys.argv[4])),dest,files,ext,inner,here/'compile.sh')
