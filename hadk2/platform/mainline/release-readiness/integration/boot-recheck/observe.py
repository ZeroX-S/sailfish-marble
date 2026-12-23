"""Serial read-only recheck after an independently observed boot change."""
import os,sys,subprocess,hashlib,time
from pathlib import Path
here=Path(__file__).resolve().parent
integ=here.parent
main=integ.parents[1]
samples=[
 ('current',integ.parent/'system/current.sh'),
 ('boot-boundary',integ/'read-boundary.sh'),
 ('probe-preserved-audio11',main/'parity/probe-preserved-audio11.sh'),
 ('probe-running-camera',main/'camera-autofocus/probe-running-camera.sh'),
 ('next-start',integ.parent/'system/next-start.sh'),
 ('gpu-events',integ/'gpu-events.sh'),
 ('watch',main/'supervision/current.sh'),
 ('display',main/'light/current/activation.sh'),
 ('android-progress',integ/'android-init/boot-health.sh')]
def main_run(d):
    f=d/'phone.py'
    if hashlib.sha256(f.read_bytes()).hexdigest()!='416cd5e256f4b8d0b302e150f47d39252b93e716d54edd493154caa8a46e7058':raise ValueError('transport')
    with (d/'collection.tsv').open('x') as w:
        for name,source in samples:
            path='post-'+name+'.log'
            if (d/path).exists():raise FileExistsError(path)
            pin=hashlib.sha256(source.read_bytes()).hexdigest()
            result=subprocess.run([sys.executable,'-B',f,source,'--seconds','43','--log',path,'--quiet'],timeout=49)
            print(name,pin,result.returncode,hashlib.sha256((d/path).read_bytes()).hexdigest(),file=w,sep='\t',flush=True)
            if result.returncode in (124,255):sys.exit(result.returncode)
            time.sleep(.75)
if __name__=='__main__':
    os.umask(0o077)
    main_run(Path(sys.argv[1]).resolve())
