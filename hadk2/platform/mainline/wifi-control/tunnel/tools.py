"""Use only the matching tools RPM in the signed Sailfish index. No installation."""
import gzip,hashlib,json,os,re,sys,tempfile,subprocess,xml.etree.ElementTree as ET
from pathlib import Path
def need(ok,n):
    if not ok:raise ValueError(n)
def sha(b):return hashlib.sha256(b).hexdigest()
def tool(d,fetch):
    root=d.parent/'signatures-20261219'
    raw=(root/'jolla.primary.xml.gz').read_bytes()
    record=json.loads((root/'complete.json').read_text())['repos']['jolla']
    need(sha(raw)==record['compressed']=='a68bdeef9400b429886e734227930b0de676c7d48490a01848490858ed703214','catalog')
    need(record['index']=='f50ee688de5204cb7912778ed712207b8952afa7c8ab3329a1c922e5373c027a','Jolla index')
    pkg,=[i for i in ET.fromstring(gzip.decompress(raw)) if i[0].text=='wireguard-tools']
    source=pkg.find('{*}location').attrib['href']
    digest=pkg.find('{*}checksum')
    size=int(pkg.find('{*}size').attrib['package'])
    need(source=='tools/aarch64/wireguard-tools-1.0.20210914+git1-1.1.4.jolla.aarch64.rpm' and
         size==64441 and digest.attrib['type']=='sha256' and pkg[1].text=='aarch64','package')
    url='https://releases.jolla.com/releases/5.3.0.26/jolla/aarch64/'+source
    f=d/Path(source).name
    if not f.exists() and fetch:
        with tempfile.TemporaryDirectory(dir=d) as out:
            p=Path(out)/'wg'
            subprocess.run(['curl','--disable','--proto','=https','--proto-redir','=https','-fsSL','--retry','1','--connect-timeout','7',
                '--max-time','26','--max-filesize',str(size),url,'-o',p],timeout=62,check=True)
            need(sha(p.read_bytes())==digest.text,'fetched file')
            p.rename(f)
    need(f.is_file() and f.resolve()==f and f.stat().st_size==size and sha(f.read_bytes())==digest.text,'recheck')
    name,=[line for line in subprocess.check_output(['bsdtar','-tf',f],text=True).splitlines() if line in ('./usr/bin/wg','./usr/sbin/wg')]
    wg=subprocess.check_output(['bsdtar','-xOf',f,name],timeout=4)
    need(wg[:6]==b'\x7fELF\x02\x01' and wg[18:20]==b'\xb7\x00' and len(wg)<250000,'ARM64 client')
    return {'rpm':f.name,'sha256':digest.text,'size':size,'url':url,'member':name,'binary':sha(wg),'bytes':len(wg)}
if __name__=='__main__':
    os.umask(0o077)
    need(sys.argv[2:] in ([],['--fetch']),'arguments')
    print(json.dumps(tool(Path(sys.argv[1]).resolve(),len(sys.argv)>2),sort_keys=True,indent=2))
