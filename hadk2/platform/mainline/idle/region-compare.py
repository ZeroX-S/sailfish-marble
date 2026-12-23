"""Use the exact same region client on the private driver, no system changes."""
from region import local,gpu,code,nt
from pathlib import Path
import sys,runpy,shlex,hashlib,subprocess,os,re,fcntl
def run(d,tag,binding):
    if not re.fullmatch(r'compare[0-9]+',tag) or d.name!='live-graphics-20261219':raise ValueError('tag')
    out=d/tag
    out.mkdir()
    generate=runpy.run_path(str(local/'region-run.py'))['trace']
    driver=d.parent/'graphics-handoff-20261219/rpm4/adaptation-marble-private-turnip-26.1.0-2.aarch64.rpm'
    client=d/'region1/client'
    assert nt.digest(driver)=='3ecde7d0cbdd362d288ab38696a4b32d5a01671ae02a5ca85b1980142103ec75'
    assert nt.digest(client)=='22e00fd6c32a5ff6cc722bce809846330801894f102dcc60979851c12bb4bd4d'
    files={'renderer.rpm':driver,'frames':client}
    base=generate(d,'pair')
    intro=r'''tar -xf -
[ "$(find . -type f |wc -l)" = 2 ]
sha256sum -c - <<'BLOBS'
'''+''.join(nt.digest(path)+'  '+key+'\n' for key,path in files.items())+r'''BLOBS
[ "$(rpm -qp --qf '%{NEVRA}' renderer.rpm)" = adaptation-marble-private-turnip-26.1.0-2.aarch64 ]
rpm -K --nosignature renderer.rpm
mkdir -p pkg runtime
chmod 711 "$w"
chmod 755 frames pkg
chmod 700 runtime
chown defaultuser runtime
(cd pkg;rpm2cpio ../renderer.rpm|"$bb" cpio -idm)
prefix=$PWD/pkg/usr/libexec/marble-turnip
(cd "$prefix";"$bb" sha256sum -s -c SHA256SUMS)
chmod 755 pkg/usr pkg/usr/libexec "$prefix" "$prefix/lib" "$prefix/lib/dri"
printf '{"file_format_version":"1.0.1","ICD":{"api_version":"1.4.348","library_path":"%s/lib/libvulkan_freedreno.so"}}\n' "$prefix" > icd.json
chmod 644 icd.json
echo "private_renderer=verified|installed=0|test_cpu=0"
'''
    cmd=base[:base.index('echo "22e00fd')]+intro+base[base.index('echo 1 > "$inst/tracing_on"'):]
    cmd=cmd[:cmd.index(' EGL_PLATFORM=null')]+''' EGL_PLATFORM=surfaceless LD_LIBRARY_PATH="$prefix/lib" VK_DRIVER_FILES="$w/icd.json" VK_ICD_FILENAMES="$w/icd.json" MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink LIBGL_DRIVERS_PATH="$prefix/lib/dri" MESA_SHADER_CACHE_DISABLE=true'''+cmd[cmd.index(' "$w/frames" "$step"'):]
    cmd=cmd.replace('for step in tiny tile cover panel;','for step in tiny tile cover panel coverds panelds panelclear recheck;')
    subprocess.run(['sh','-n'],input=cmd,text=True,check=True)
    (out/'run.sh').write_text(cmd)
    ssh=nt.build.transport(binding)+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','3','67','taskset','-c','0','nice','-n','19','sh','-c',cmd])]
    with Path(nt.build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        r=nt.build.send_paced(ssh,files,out)
    t=(r.stdout+r.stderr).decode(errors='replace')+'exit='+str(r.returncode)+'\n'
    (out/'run.log').write_text(t)
    print('\n'.join(l for l in t.splitlines() if not re.match('^[0-9]+[.]',l))[-1300:])
    print('irq_errors='+str(t.count('AHBERROR')))
    return r.returncode
if __name__=='__main__':
    os.umask(0o077)
    sys.exit(run(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3])))
