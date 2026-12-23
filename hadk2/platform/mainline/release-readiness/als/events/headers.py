#!/usr/bin/env python3
"""Resolve only the required C++/Qt packages against the verified SFOS index."""
import hashlib,json,os,subprocess,sys,xml.etree.ElementTree as ET,gzip,tempfile
from pathlib import Path
def check(ok,why):
    if not ok:raise ValueError(str(why))
def digest(f):
    with f.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
names={'gcc-c++','libstdc++-devel','qt5-qtcore-devel','qt5-qtdbus-devel','qt5-qtnetwork-devel','qt5-qtsensors-devel','qt5-tools'}
mce_names={"libiphb-devel","libngf-devel","mce-headers","usb-moded-devel"}
def select(d,fetch,selected=names):
    idx=d.parent/'signatures-20261219/jolla.primary.xml.gz'
    check(digest(idx)=='a68bdeef9400b429886e734227930b0de676c7d48490a01848490858ed703214','index')
    out=d/'headers'
    if fetch:out.mkdir(exist_ok=True,mode=0o700)
    result={}
    for pkg in ET.fromstring(gzip.decompress(idx.read_bytes())):
        n=pkg[0].text
        if n not in selected:continue
        loc=pkg.find('{*}location').get('href')
        arch='noarch' if n=='mce-headers' else 'aarch64'
        check(n not in result and pkg[1].text==arch and loc=='oss/'+arch+'/'+Path(loc).name,n)
        h=pkg.find('{*}checksum')
        check(h.get('type')=='sha256','digest algorithm')
        size=int(pkg.find('{*}size').get('package'))
        check(0<size<=14_000_000,'length')
        url='https://releases.jolla.com/releases/5.3.0.26/jolla/aarch64/'+loc
        f=out/Path(loc).name
        if fetch and not f.exists():
            with tempfile.TemporaryDirectory(dir=out) as tmp:
                file=Path(tmp)/'rpm'
                print(n,size,file=sys.stderr,flush=True)
                subprocess.run(['curl','--disable','-fsSL','--proto','=https','--proto-redir','=https','--retry','2','--connect-timeout','8',
                            '--max-time','95','--max-filesize',str(size),url,'-o',file],check=True,timeout=308)
                check(digest(file)==h.text and file.stat().st_size==size,n)
                file.rename(f)
        check(not f.is_symlink() and f.is_file() and f.stat().st_size==size and digest(f)==h.text,n)
        result[n]=dict(file=f.name,url=url,size=size,sha256=h.text)
    check(set(result)==selected,'coverage')
    return result
if __name__=='__main__':
    os.umask(0o077)
    check(sys.argv[2:] in ([],['--fetch']),'arguments')
    print(json.dumps(select(Path(sys.argv[1]).resolve(),len(sys.argv)==3),sort_keys=True,indent=2))
