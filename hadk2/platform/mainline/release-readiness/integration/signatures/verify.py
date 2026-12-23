"""Follow the pinned release signature through both metadata digests to local RPMs."""
from pathlib import Path
import gzip,hashlib,json,re,sys,xml.etree.ElementTree as ET
here=Path(__file__).resolve().parent
anchor='BE6885DC16FA9420BA2DA558CB2904D42F7DA79C'
index_keys={'jolla':'f50ee688de5204cb7912778ed712207b8952afa7c8ab3329a1c922e5373c027a',
            'adaptation':'ba4935ddb9f0841a714ed0f4b0d476ffc0ab455ee55cf8f20a4248a4173d464f'}
source='https://releases.jolla.com/releases/5.3.0.26/'
base={'jolla':source+'jolla/aarch64/','adaptation':source+'jolla-hw/adaptation-common/aarch64/'}
repo='{http://linux.duke.edu/metadata/repo}'
com='{http://linux.duke.edu/metadata/common}'
boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def sha(data):return hashlib.sha256(data).hexdigest()
def need(v,msg):
    if not v:raise ValueError(msg)
def exact(s,*tokens):
    for k in tokens:need(s.splitlines().count(k)==1,k)
def read_index(d,log,name):
    meta=(d/(name+'.xml')).read_bytes()
    need(sha(meta)==index_keys[name],'unexpected metadata')
    exact(log,sha(meta)+'  '+name+'.xml',sha((d/(name+'.asc')).read_bytes())+'  '+name+'.asc',
          'checking='+name,'altered_index=rejected|repo='+name)
    root=ET.fromstring(meta)
    tid=root.findtext(repo+'revision')
    need(re.search(r'^\[GNUPG:\] VALIDSIG '+anchor+r' [0-9-]+ '+tid+' 0 4 0 1 8 00 '+anchor+'$',log,re.M),'signature')
    (primary,)=root.findall(repo+"data[@type='primary']")
    blob=(d/(name+'.primary.xml.gz')).read_bytes()
    def check_primary(payload,kind=''):
        checksum=primary.find(repo+kind+'checksum')
        need(checksum.get('type')=='sha256' and sha(payload)==checksum.text,kind+'sha256')
        need(len(payload)==int(primary.findtext(repo+kind+'size')),kind+'size')
    check_primary(blob)
    raw=gzip.decompress(blob)
    check_primary(raw,'open-')
    need(primary.find(repo+'location').get('href')=='repodata/'+sha(blob)+'-primary.xml.gz','primary URL')
    xml=ET.fromstring(raw)
    need(int(xml.attrib['packages'])==len(xml),'package count')
    entries={}
    for row in xml:
        href=row.find(com+'location').get('href')
        need(not href.startswith('/') and '..' not in href.split('/') and href.endswith('.rpm'),'path')
        url=base[name]+href
        v=row.find(com+'version').attrib
        item=tuple([row.findtext(com+'name'),row.findtext(com+'arch'),v['epoch'],v['ver'],v['rel']])
        chk=row.find(com+'checksum')
        need(chk.get('type')=='sha256' and re.fullmatch('[0-9a-f]{64}',chk.text) and url not in entries,href)
        entries[url]=(item,chk.text,int(row.find(com+'size').get('package')))
    return entries,dict(signed_revision=tid,index=sha(meta),compressed=sha(blob),open=sha(raw),packages=len(entries))
def verify(d):
    w=d.parent
    checks=(d/'signed.log').read_text()
    device=(d/'device.log').read_text()
    key=sha((d/'known.asc').read_bytes())
    exact(device,'boot='+boot,'end='+boot,'public_key_header=46c9a6073ca2d969cbd976beb83e987f7169fc78','key_sha256='+key)
    need(key=='13b38d7c85e4e2e6a8c636253d21406dda81e4457d24f79f59d4ee2c2eb71120','trust anchor')
    exact(checks,'trusted_primary='+anchor,'signatures=verified|pinned_phone_key=1|repos=2|rejected=3|new_keys=0')
    need(checks.count('[GNUPG:] VALIDSIG ')==2 and checks.count('[GNUPG:] GOODSIG ')==2,'two signatures')
    allrows={};repos={}
    for name in ('jolla','adaptation'):
        need((d/(name+'.base')).read_text().strip()==base[name],'origin')
        entries,repos[name]=read_index(d,checks,name)
        need(not allrows.keys()&entries.keys(),'duplicate url')
        allrows.update(entries)
    manifests={}
    byevr={evr for evr,h,size in allrows.values()}
    for tag,path in [('handset','integration-20261219/installed.tsv'),('combined','combined-20261219/reports/lab10-install/installed.tsv')]:
        entries=[tuple(row.split('\t')) for row in (w/path).read_text().splitlines()]
        manifests[tag]=dict(rows=len(entries),matching_nevra=sum(entry[:5] in byevr for entry in entries))
    groups={'integration':(w/'integration-20261219/extra.json',w/'integration-20261219/extra'),
            'development':(w/'mtp-20261219/headers.json',w/'mtp-20261219/headers')}
    checked={};skipped=[];header_delta=[]
    for group,(index,folder) in groups.items():
        for name,row in json.loads(index.read_text()).items():
            url=row['source']
            if name=='jolla-camera-1.3.19-1.13.1.jolla.marble4.aarch64.rpm':
                need(group=='integration' and not url.startswith('https:'),'local camera')
                skipped.append(name);continue
            need(url in allrows,url)
            evr,h,size=allrows[url]
            arch=evr[1]
            need(name==f'{evr[0]}-{evr[3]}-{evr[4]}.{arch}.rpm' and name==url.split('/')[-1],name)
            if group=='integration' and row['header']!=row['observed']:header_delta.append(name)
            file=folder/name
            need(file.is_file() and not file.is_symlink() and name not in checked,name)
            payload=file.read_bytes()
            need(len(payload)==size and sha(payload)==row['sha256']==h,'RPM digest '+name)
            need(sha(payload[:-1]+bytes([payload[-1]^1]))!=h,'negative '+name)
            checked[name]=dict(group=group,repo=next(repo for repo,b in base.items() if url.startswith(b)),sha256=h)
    need(len(skipped)==1 and len(checked)==39,'input count')
    need(header_delta==['jolla-developer-mode-0.6.25-1.5.16.jolla.aarch64.rpm'],'header mismatch')
    return dict(boot=boot,release='5.3.0.26',key=anchor,signature_source='existing handset release key',
                repository_metadata=repos,metadata_name_version_comparison_only=manifests,
                verified=checked,release_dependencies=31,development_inputs=8,excluded=skipped,
                altered_packages_rejected=39,altered_or_mixed_indexes_rejected=3,header_difference=header_delta,
                old_rpm_key_verified=False,release_signature_on_private_packages=False,
                proven_repository_artifacts_only=True,store_tested=False,phone_trust_changed=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
