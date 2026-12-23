"""A private side-by-side test binary, with no unit, triggers or activation."""
from gateway import candidate
from native import HERE, Path, os, sys, raw, need, sha, build, re, fcntl,invoke
from exercise import inputs,bundle,single,artifacts,save
from split import split_inputs
from verify import HOST
import subprocess
NEVRA='adaptation-marble-connmand-trial-1.40+git44-1.aarch64'
ID=NEVRA.split('-1.40+git44')[0]
BIN='/usr/libexec/marble-net-test/connmand'
def recipe():
    return (HERE.parents[2]/'supervision/pack.sh').read_text().replace('supervision.spec','helper.spec').replace(
        'adaptation-marble-service-watch-0.1-1',NEVRA[:-8]).replace('watch.rpm','manager.rpm')
def prepare(d,slot,binding):
    need(re.fullmatch('pack[0-9]+',slot),'slot')
    manifest=raw(d.parent/'sensor-events-20261219/build16/inputs.sha256')
    need(sha(manifest)=='b36ae39f37ff17132304ff304b532e6f3987fddace839df2ddf52f108600a4c0','tools')
    parts={}
    for row in manifest.decode().splitlines():
        pin,k=row.split('  ')
        if k.startswith('tools/'):
            f=d.parent/'usb-supply-20261219'/k
            need(build.digest(f)==pin,k)
            parts[k]=f
    data=candidate(d,'gateway2')
    need(sha(data)=='6aeec681c8fecbcf02084636263c47f0b2bd53dc1d97e8f6ccdf8aacdae805b9','artifact')
    for trial in ['case6','case7','case8']:
        s=raw(d/trial/'run.log').decode()
        need(s.count('split_kept=1|ethernet=ipv4|ipv6_default=0|stage=data')==2 and 'phone_probe_exit=0|' in s and
            'manager_artifact=split-fixed|sha='+sha(data) in s and s.count('critical=0|late6=0')==2,'validation')
    invoke(d,d/slot,binding,parts,{'split-fixed':data,'helper.spec':raw(HERE/'helper.spec')},recipe(),['manager.rpm'])
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==4,'WORK packN BINDING')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        prepare(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
