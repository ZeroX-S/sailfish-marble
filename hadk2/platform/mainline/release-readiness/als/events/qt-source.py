#!/usr/bin/env python3
"""Recreate the patched backend out of the signed release's exact debug sources."""
import sys,os,hashlib,subprocess,xml.etree.ElementTree as ET,gzip,tempfile,re
from pathlib import Path
from headers import digest,check
here=Path(__file__).resolve().parent
name='qt5-qtsensors-debugsource-5.6.3+git4-1.6.6.jolla.aarch64.rpm'
pin='3dcca1df8ffff269d4dc70f81f15642202b6f8a28fd23b94ba04f6231ff1c530'
base='./usr/src/debug/qt5-qtsensors-5.6.3+git4-1.6.6.jolla.aarch64/src/plugins/sensors/sensorfw/'
def unpack(d,target,fetch=False):
    path=d/name
    idx=d.parent/'signatures-20261219/jolla.primary.xml.gz'
    check(digest(idx)=='a68bdeef9400b429886e734227930b0de676c7d48490a01848490858ed703214','index')
    tree=ET.fromstring(gzip.decompress(idx.read_bytes()))
    row,=[r for r in tree if r[0].text=='qt5-qtsensors-debugsource' and r[1].text=='aarch64']
    check(row.findtext('{*}checksum')==pin and row.find('{*}location').get('href')=='oss/aarch64/'+name,'metadata')
    if fetch and not path.exists():
        with tempfile.TemporaryDirectory(dir=d) as tmp:
            f=Path(tmp)/'input'
            subprocess.run(['curl','--disable','-fsSL','--proto','=https','--proto-redir','=https','--max-time','32',
                '--max-filesize','141787','-o',f,'https://releases.jolla.com/releases/5.3.0.26/jolla/aarch64/oss/aarch64/'+name],timeout=38,check=True)
            check(digest(f)==pin,'download')
            f.rename(path)
    check(digest(path)==pin and not path.is_symlink(),'rpm')
    target.mkdir()
    members=subprocess.check_output(['bsdtar','-tf',path],text=True).splitlines()
    for m in members:
        if m==base+".moc" or not m.startswith(base) or not m.endswith(('.cpp','.h','.moc')):continue
        key=m[len(base):]
        check(re.fullmatch(r'(?:[.]moc/)?[A-Za-z0-9_]+[.](?:cpp|h|moc)',key),key)
        out=target/key
        out.parent.mkdir(parents=True,exist_ok=True)
        with out.open('xb') as fd:subprocess.run(['bsdtar','-xOf',path,m],stdout=fd,timeout=4,check=True)
    check(len(list(target.glob('*.cpp')))==14 and len(list((target/'.moc').glob('*.cpp')))==13,'coverage')
def patched(d,out):
    unpack(d,out)
    subprocess.run(['git','apply','--whitespace=error',here/'ambient.patch'],cwd=out,check=True)
if __name__=='__main__':
    os.umask(0o077)
    check(sys.argv[2:] in ([],['--fetch']),'arguments')
    d=Path(sys.argv[1]).resolve();unpack(d,d/'qt-orig',len(sys.argv)>2)
