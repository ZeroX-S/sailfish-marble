"""Package only. The command does not control the Android container or the real root."""
from derive import *
sys.path.insert(0,str(here.parents[2]/'als/events'))
import build
def build_rpm(d,label):
    need(d.name=='boot-policy-20261220' and re.fullmatch('build[0-9]+',label),'destination')
    body=candidate(d)
    need(hashes(body)==(d/'sources.sha256').read_bytes(),'source')
    parts={}
    for row in pinned(d.parent/'sensor-events-20261219/build16/inputs.sha256','b36ae39f37ff17132304ff304b532e6f3987fddace839df2ddf52f108600a4c0').decode().splitlines():
        h,k=row.split('  ')
        if k.startswith('tools/'):
            f=d.parent/'usb-supply-20261219'/k
            need(build.digest(f)==h and f.resolve()==f,k)
            parts[k]=f
    need(len(parts)==5,'toolchain')
    with Path(build.__file__).open('rb') as guard:
        fcntl.flock(guard,fcntl.LOCK_EX|fcntl.LOCK_NB)
        need(build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','runner')
        build.names=['policy.rpm']
        cmd,inner=build.scripts()
        cmd=edit(cmd,'717ffe79-92d6-44ea-80ed-e52a7fd3abc7',BOOT)
        cmd=edit(cmd,'work=$(mktemp',"""[ "$(pidof lipstick):$(pidof sensorfwd):$(pidof connmand):$(pidof pulseaudio)" = 14563:8340:6111:14532 ] ||exit 23
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(rpm -q adaptation-marble-init-policy)" = adaptation-marble-init-policy-0.1-1.current1.aarch64 ]
[ "$(lxc-info -n android -pH)" = 1719 ]
[ "$(cat /sys/class/net/wlan0/carrier)" = 1 ]
work=$(mktemp""")
        inner=edit(inner,'size=448m','size=48m')
        out=d/label
        out.mkdir()
        for k,b in body.items():
            p=out/'source'/k;p.parent.mkdir(exist_ok=True,parents=True);p.write_bytes(b)
            parts['source/'+k]=p
        build.submit(bindings(d),out,parts,cmd,inner,here/'rpm.sh')
        print(sha(artifact(d,label)))
def artifact(d,label):
    path=d/label/'policy.rpm'
    data=path.read_bytes()
    rec=(path.parent/'build.log').read_text()
    need('package='+NEXT+'|' in rec and 'private_build_cleaned=yes|rc=0' in rec and rec.endswith('exit=0\n')
          and 'production_pid=8340' in rec and 'final_pid=8340' in rec and sha(data)+'  policy.rpm' in rec,'rpm metadata')
    files=candidate(d)
    for k,b in files.items():need((path.parent/'source'/k).read_bytes()==b,k)
    files.pop('launch.spec')
    need(load_rpm(path)==files,'readback')
    return data
if __name__=='__main__':
    os.umask(0o077)
    if len(sys.argv)!=4 or sys.argv[2]!='--package':raise SystemExit('DIR --package buildN')
    build_rpm(Path(sys.argv[1]).resolve(),sys.argv[3])
