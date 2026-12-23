"""Verify the exact version of the network client library on marble."""
from pathlib import Path
import hashlib,os,sys,subprocess,tempfile,time,json
PINS={
 'libsoup3-devel':(118309,'552198ff4c5c724e979121c0ed94a428f6aeec64041f051924cb5a95d5832044'),
 'libsoup3-debugsource':(307263,'e58168179ee3c756ac5d745fa3e905d26ba450c7684a82aaaa167645a043ed34')}
def release(d,fetch=False):
    if d.name!='http-session-20261220' or d.stat().st_mode&0o077 or d.resolve()!=d:raise ValueError('workspace')
    ret={}
    for key,(size,checksum) in PINS.items():
        f=d/(key+'-3.8.0+git1-1.3.1.jolla.aarch64.rpm')
        if not os.path.lexists(f) and fetch:
            with tempfile.TemporaryDirectory(dir=d) as tmp:
                path=Path(tmp)/'package'
                url='https://releases.jolla.com/releases/5.3.0.26/jolla/aarch64/oss/aarch64/'+f.name
                subprocess.run(['curl','--disable','--proto','=https','--proto-redir','=https','-fsSL','--retry','1',
                    '--max-time','25','--connect-timeout','5','--max-filesize',str(size),'--limit-rate','300k',url,'-o',path],
                    timeout=60,check=True)
                if hashlib.sha256(path.read_bytes()).hexdigest()!=checksum:raise ValueError('download')
                path.rename(f)
                time.sleep(.4)
        if f.resolve()!=f or f.stat().st_size!=size or hashlib.sha256(f.read_bytes()).hexdigest()!=checksum:raise ValueError('digest')
        ret[key]=f
    return ret
if __name__=='__main__':
    os.umask(0o077)
    if sys.argv[2:] not in ([],['--fetch']):raise ValueError('DIR [--fetch]')
    print(json.dumps({k:[f.name,*PINS[k]] for k,f in release(Path(sys.argv[1]).resolve(),len(sys.argv)==3).items()},indent=2,sort_keys=True))
