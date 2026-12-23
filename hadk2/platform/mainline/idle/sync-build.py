"""Build one client. Do not relax the earlier registry-only client's gates."""
from region import nt,gpu,local
import re,sys,fcntl,os
from pathlib import Path
def main(d,tag,binding):
    nt.check(d.name=='live-graphics-20261219' and re.fullmatch('child[0-9]+',tag),'scope')
    with Path(nt.build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        ext,inner=nt.scripts()
        inputs=nt.sources(d.parent/'graphics-client-20261219')
        for path,h in inputs.values():nt.check(not path.is_symlink() and nt.digest(path)==h,path)
        dest=d/tag
        dest.mkdir()
        exe=(local/'sync-client.c').read_text()
        nt.check(exe.count('eglSwapBuffers(')==1 and exe.count('wl_subsurface_set_sync(')==1 and
          not re.search(r'wl_surface_(commit|attach)|get_shell_surface|_set_desync|wl_seat_|wl_output_',exe),'synchronized child only')
        cfile=dest/'wayland.c';cfile.write_text(exe)
        files={k:path for k,(path,h) in inputs.items()}
        files['source/wayland.c']=cfile
        recipe=(gpu/'client/compile.sh').read_text().split('if grep -E')[0]
        recipe=recipe.replace(' -l:libwayland-client.so.0',' -l:libwayland-egl.so.1 -l:libwayland-client.so.0')
        recipe=recipe.replace('gcc -dumpfullversion',"""echo 'de9d85ed6f2b3e3a4b1744c2c2862e68da64649d5365aee14ab1014bea7af5c0  /usr/lib64/libwayland-egl.so.1'|sha256sum -c -
gcc -dumpfullversion""")
        recipe+='''if grep -E 'wl_shell_interface|xdg_shell|wl_seat_interface|input_method' symbols;then exit 45;fi
for name in wl_subcompositor_interface eglSwapBuffers wl_egl_window_create;do grep -q "$name" symbols;done
echo 'profile=one-sync-child|shell=absent|input=absent'
'''
        (dest/'recipe').write_text(recipe)
        nt.build.submit(nt.build.transport(binding),dest,files,ext,inner,dest/'recipe')
if __name__=='__main__':
    os.umask(0o077)
    main(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
