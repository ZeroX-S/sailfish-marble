"""Compile one Qt 5.6 unit against matching 5.3.0.26 headers on an idle device."""
from pathlib import Path
import sys,os,fcntl,re
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parents[1]/'wifi-control/tunnel/daemon'))
from native import build,invoke,need,raw,sha
def add(parts,path,h):
    need(path.is_file() and not path.is_symlink() and build.digest(path)==h,path.name)
    parts['tools/'+path.name]=path
def compile_editor(d,tag,binding):
    need(d.name=='keyboards-20261220' and re.fullmatch('build[0-9]+',tag),'new build directory')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        need(build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','builder')
        mf=raw(d.parent/'brightness-20261219/qt1/inputs.sha256')
        need(sha(mf)=='ea966a077fbd93e4bce441b004966989ff846d2215e5d1518c0fdde67199e04a','tools')
        parts={}
        for row in mf.decode().splitlines():
            pin,k=row.split('  ')
            if k.startswith('tools/') and not k.startswith(('tools/qt5-qtsensors','tools/qt5-qtdbus')):
                path=d.parent/'sensor-events-20261219/headers'/k[6:]
                if not path.exists():path=d.parent/'usb-supply-20261219'/k
                add(parts,path,pin)
        add(parts,d.parent/'gallery-20261219/headers/qt5-qtgui-devel-5.6.3+git61-1.20.1.jolla.aarch64.rpm','908eeab267a678ef729edd1badafe72a7d1ad6862a6dc9b46232fe36cdcba3b2')
        add(parts,d/'upstream/qt5-qtdeclarative-devel-5.6.3+git28-1.9.5.jolla.aarch64.rpm','a0eed80b42843af6daaceb2a7f57022afe88493ac4a77ecf571256277331a7eb')
        need(len(parts)==15,'compiler files')
        invoke(d,d/tag,binding,parts,{'fixture.cpp':raw(here/'fixture.cpp')},(here/'compile.sh').read_text(),['editor'])
if __name__=='__main__':
    os.umask(0o077)
    compile_editor(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
