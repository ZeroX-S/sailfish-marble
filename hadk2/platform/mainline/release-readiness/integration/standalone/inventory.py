#!/usr/bin/env python3
"""Inventory every private assembly input, including the explicit device-config substitution."""
from pathlib import Path
import hashlib,sys,runpy,json,os,tarfile,gzip,re,xml.etree.ElementTree as ET
here=Path(__file__).resolve().parent
sig=here.parent/'signatures'
acquired=runpy.run_path(str(sig/'materialize.py'))
sha=acquired['sha'];header=acquired['header'];need=acquired['need']
reg=runpy.run_path(str(sig/'catalog.py'))
def read(path):return json.loads(path.read_text())
def inputs(d):
    w=d.parent;s=w/'signatures-20261219';r=w/'combined-20261219'
    hashes=r/'reports/lab10-install/installed.tsv'
    need(sha(hashes)=='0dddf4736d9d4f14537e8b5d50db84783dc0a2d2c23768101eca4e0193e2364d','manifest')
    catalog=reg['catalog'](s)
    meta=read(s/'materialized.json')
    need(len(catalog['packages'])==len(meta['packages'])==742,'official inputs')
    known={};trust={}
    def add(path,h,origin):
        need(path.is_file() and not path.is_symlink() and sha(path)==h,str(path))
        hdr=header(path)
        need(hdr not in known and re.fullmatch(r'[0-9a-f]{40}',hdr),'header collision')
        known[hdr]=(path,h,origin)
        return hdr
    for row,entry in zip(catalog['packages'],meta['packages']):
        h=row['sha256']
        observed=add(s/'packages'/(h+'.rpm'),h,'signed-index:'+row['repo'])
        need(entry==dict(sha256=h,rpm_header=observed) and observed==row['combined'],'release '+h)
    obs=s/'obs'
    need(sha(obs/'repomd.xml')==sha(obs/'server-repomd.xml')=='468ad4f7055065e859fc32e0bb7ae6e0df9919d94176829a95ef28e1ef91dfd0','OBS xml')
    need(sha(obs/'primary.xml.gz')=='70d4ebf68e239ee15166f499bf87e946d86922bf593181b349c09edbea4e4466','OBS gz')
    raw=gzip.decompress((obs/'primary.xml.gz').read_bytes())
    need(hashlib.sha256(raw).hexdigest()=='9fc3f5e7d9e5e37781c11019a5a9e062faa7069b7f575533fa057f54da6484cf','OBS primary')
    ns='{http://linux.duke.edu/metadata/common}'
    for row in ET.fromstring(raw):
        n=row.findtext(ns+'name')
        if n not in ('droid-config-halium','qt5-qpa-hwcomposer-plugin'):continue
        f=row.find(ns+'location').get('href').split('/')[-1]
        add(obs/f,row.findtext(ns+'checksum'),'obs-index-no-detached-signature')
    need(len(known)==744,'OBS count')
    paths=w/'integration-20261219'
    camera='jolla-camera-1.3.19-1.13.1.jolla.marble4.aarch64.rpm'
    add(paths/'extra'/camera,read(paths/'extra.json')[camera]['sha256'],'private-camera')
    need(sha(r/'final.sha256')=='b9115a6c699dc0f033ba5d4ec7e8295159b8b5c186382bdcb7113ec25f047857','board')
    for row in (r/'final.sha256').read_text().splitlines():
        h,rel=row.split()
        f=paths/'board/final1'/rel
        cat='private-board'
        if rel.startswith('base/'):cat='recovered-device-configuration'
        if 'adaptation-marble-dsme-temperature-' in rel:f=w/'sleep-20261219/timing-rpm/updated.rpm'
        if 'adaptation-marble-mce-memory-' in rel:f=paths/'monitor'/Path(rel).name
        if 'adaptation-marble-usb-modes-' in rel:f=w/'mtp-20261219'/Path(rel).name
        ident=add(f,h,cat)
        if cat.startswith('recovered'):recovered=ident
    for f in sorted((w/'hybris-full-20261219/pkg01/new').glob('*.rpm')):
        add(f,sha(f),'private-graphics')
    kernel=w/'kernel-power-20261219/packaging/kernel-adaptation-halium-marble-hadk2-7.2.8-1.aarch64.rpm'
    add(kernel,'601d799c0bccf9fb4cfa78767db156ac47217403b05aac33e9829b798de71167','private-kernel')
    need(len(known)==794,'all packages')
    entries=[]
    for line in hashes.read_text().splitlines():
        n,a,e,v,t,h=line.split('\t')
        if n=='gpg-pubkey':
            trust[v]=dict(header=h,release=t)
            continue
        if n=='droid-config-halium-marble':
            need(h=='48abd3e706bc77f068733ba09795f73deeb937d3' and t=='5' and h not in known,'device template')
            h=recovered;t='5.recovered1'
        need(h in known,n+' '+h)
        path,digest,origin=known.pop(h)
        entries.append(dict(group=origin,name=n,arch=a,epoch=e,version=v,release=t,header=h,
                            relative=str(path.relative_to(w)),sha256=digest,bytes=path.stat().st_size))
    need(not known and len(entries)==794 and len(trust)==2,'uncovered entries')
    return dict(release='5.3.0.26',kernel='7.2.8-marble-hadk2',assembly=entries,
                existing_trust_records=trust,substitutions=['droid-config-halium-marble'],production_install=False)
def pack(d,records):
    dest=d/'private-inputs.tar'
    need(not dest.exists(),'fresh package archive required')
    manifest=''.join(r['sha256']+'  data/'+r['sha256']+'.rpm\n' for r in records)
    expected=''.join('\t'.join(row[k] for k in ('name','arch','epoch','version','release','header'))+'\n' for row in records)
    with tarfile.open(dest,'x:') as tar:
        def put(path,source):
            info=tarfile.TarInfo(path);info.mode=0o600;info.size=source.stat().st_size
            with source.open('rb') as stream:tar.addfile(info,stream)
        for r in sorted(records,key=lambda rec:rec['sha256']):put('data/'+r['sha256']+'.rpm',d.parent/r['relative'])
        for name,text in [('SHA256SUMS',manifest),('expected.tsv',expected)]:
            (d/name).write_text(text)
            put(name,d/name)
    print('archive='+sha(dest),file=sys.stderr)
if __name__=='__main__':
    os.umask(0o077)
    root=Path(sys.argv[1]).resolve(); inventory=inputs(root)
    if sys.argv[2:]==['--pack']:pack(root,inventory['assembly'])
    print(json.dumps(inventory,sort_keys=True,indent=2))
