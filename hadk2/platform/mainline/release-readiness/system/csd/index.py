#!/usr/bin/env python3
"""Official 5.3.0.26 CSD package metadata. Read only. Never extract test media."""
from pathlib import Path
import xml.etree.ElementTree as ET
import os,re,sys,hashlib,gzip,json,subprocess,tempfile,tarfile
here=Path(__file__).resolve().parent
def need(x,err):
    if not x:raise ValueError(str(err))
def sha(b):return hashlib.sha256(b).hexdigest()
def check(f,h):
    need(not f.is_symlink() and f.is_file(),f)
    b=f.read_bytes();need(sha(b)==h,f)
    return b
def packages(d):
    s=d.parent/'signatures-20261219'
    need((s/'jolla.base').read_text().strip()=='https://releases.jolla.com/releases/5.3.0.26/jolla/aarch64/','source')
    tree=ET.fromstring(gzip.decompress(check(s/'jolla.primary.xml.gz','a68bdeef9400b429886e734227930b0de676c7d48490a01848490858ed703214')))
    result={}
    providers=[]
    for p in tree:
        name=p[0].text
        fmt=p.find('{*}format')
        def entries(kind):return [x.attrib for x in fmt.findall('{*}'+kind+'/{*}entry')]
        prov=[x['name'] for x in entries('provides')]
        if 'csd-content' in prov:providers.append(name)
        if name not in ('csd','csd-content-default','csd-content-shimmer','csd-mtk','qt5-qtmultimedia-plugin-mediaservice-gstmediacapture'):continue
        href=p.find('{*}location').get('href')
        need(re.fullmatch('(non-oss|oss)/(noarch|aarch64)/(csd|qt5)[A-Za-z0-9.+_-]*[.]rpm',href),'location')
        result[name]={'file':Path(href).name,'url':(s/'jolla.base').read_text().strip()+href,
            'license':fmt.find('{*}license').text,'sha256':p.find('{*}checksum').text,'summary':p.find('{*}summary').text,
            'bytes':int(p.find('{*}size').get('package')),'requires':entries('requires'),'provides':prov}
        need(p.find('{*}checksum').get('type')=='sha256','algorithm')
    need(providers==['csd-content-default'] and len(result)==5,'content provider')
    need(all(v['license']=='Proprietary' for k,v in result.items() if k.startswith('csd')),'package license')
    return result
def tool(d,fetch=False,name='csd'):
    p=packages(d)[name]
    if name=='qt5-qtmultimedia-plugin-mediaservice-gstmediacapture':
        need(p['bytes']==73404 and p['sha256']=='23f8ee94b896e792d7fed29574cda970b538cdfea2fb31b055ff87edf7ef1658','capture')
    elif name=='csd-content-default':
        need(p['sha256']=='bf758e584ad48b0010a1c28e26a853180d7d4a7ca4b9eb0379915bf6fe2d1216' and p['bytes']==46868812,'content')
    else:need(name=='csd' and p['sha256']=='e53db694f670f0179de33b3b600a0058befa4ee0d42e723e13643cf5661c4060' and p['bytes']==2316837,'base rpm')
    path=d/p['file']
    if fetch and not path.exists():
        with tempfile.TemporaryDirectory(dir=d) as tmp:
            f=Path(tmp)/'test'
            subprocess.run(['curl','--disable','-fsSL','--proto','=https','--proto-redir','=https',
                '--retry','1','--connect-timeout','8','--max-time','128','--max-filesize',str(p['bytes']),
                '--limit-rate','720K','-o',str(f),p['url']],check=True,timeout=265)
            check(f,p['sha256'])
            f.rename(path)
    need(path.stat().st_size==p['bytes'],'size')
    check(path,p['sha256'])
    return path
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(d.name=='csd-20261219','destination')
    if sys.argv[2:]==['--fetch-plugin']:print(tool(d,True,'qt5-qtmultimedia-plugin-mediaservice-gstmediacapture').name)
    elif sys.argv[2:]==['--fetch-content']:print(tool(d,True,'csd-content-default').name)
    elif sys.argv[2:]==['--fetch-tool']:print(tool(d,True).name)
    else:
        need(len(sys.argv)==2,'DIRECTORY [--fetch-tool]')
        print(json.dumps(packages(d),sort_keys=True,indent=2))
