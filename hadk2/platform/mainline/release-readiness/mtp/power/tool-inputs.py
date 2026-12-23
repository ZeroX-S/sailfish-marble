#!/usr/bin/env python3
"""Fetch a bounded set from the previously verified Jolla index. No installer."""
import hashlib,sys,gzip,json,subprocess,os,shutil,tempfile,xml.etree.ElementTree as E
from pathlib import Path
def check(ok,name):
    if not ok:raise ValueError(name)
def sha(f):
    with f.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
def inputs(d,fetch=False):
    root=d.parent/'signatures-20261219'
    headers=d.parent/'mtp-20261219/headers'
    idx=root/'jolla.primary.xml.gz'
    meta=json.loads((root/'complete.json').read_text())
    check(sha(idx)==meta['repos']['jolla']['compressed'] and meta['repos']['jolla']['index']=='f50ee688de5204cb7912778ed712207b8952afa7c8ab3329a1c922e5373c027a','trusted index')
    need=set('cpp gcc binutils libgomp gmp mpfr mpc glibc-headers linux-glibc-devel libxcrypt-devel glibc-devel glib2-devel systemd-devel dbus-devel kmod-devel libdsme-devel sailfish-access-control-devel ssu-sysinfo-devel rpm-build rpm-build-libs elfutils-libelf elfutils-libs'.split())
    packages={}
    for pkg in E.fromstring(gzip.decompress(idx.read_bytes())):
        name=pkg[0].text
        if name not in need:continue
        relative=pkg.find('{*}location').get('href')
        f=pkg.find('{*}checksum')
        check(f.get('type')=='sha256' and pkg[1].text=='aarch64' and relative=='oss/aarch64/'+Path(relative).name and name not in packages,name)
        packages[name]=dict(file=Path(relative).name,url='https://releases.jolla.com/releases/5.3.0.26/jolla/aarch64/'+relative,
                sha256=f.text,size=int(pkg.find('{*}size').get('package')))
    check(need==packages.keys() and len(packages)==22 and sum(x['size'] for x in packages.values())<54000000,'package boundaries')
    out=d/'tools'
    if fetch:out.mkdir(exist_ok=True,mode=0o700)
    for name,row in packages.items():
        dest=out/row['file']
        if not dest.exists() and fetch:
            print(name,row['size'],file=sys.stderr,flush=True)
            with tempfile.TemporaryDirectory(dir=out) as tmp:
                target=Path(tmp)/'input'
                if (headers/dest.name).is_file():shutil.copyfile(headers/dest.name,target)
                else:
                    subprocess.run(['curl','--disable','--proto','=https','--proto-redir','=https','-fsSL','--connect-timeout','8','--max-time','135',
                                    '--max-filesize',str(row['size']),'--retry','2','--retry-delay','2',row['url'],'-o',target],check=True,timeout=420)
                check(sha(target)==row['sha256'],name)
                target.rename(dest)
        check(dest.is_file() and not dest.is_symlink() and dest.stat().st_size==row['size'] and sha(dest)==row['sha256'],name)
    return packages
if __name__=='__main__':
    os.umask(0o077)
    check(sys.argv[2:] in ([],['--fetch']),'unknown option')
    print(json.dumps(inputs(Path(sys.argv[1]).resolve(),len(sys.argv)==3),indent=2,sort_keys=True))
