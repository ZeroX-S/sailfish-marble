#!/usr/bin/env python3
"""One offline, private, unbooted tree from the clean RPM transaction and verified Android trees.
This builder has no extraction, installation, mounting or device transport operation.
"""
import os,sys,time,re,hashlib,stat,tarfile,io,json,shutil,tempfile,runpy,collections
from pathlib import Path
from compression import zstd
from layout_data import actual,need,filename,scope,sha,TARGET,records
from payloads import fetch
here=Path(__file__).resolve().parent
source=runpy.run_path(str(here.parent/'donor-package.py'))
READBACK='7904cfca5812618b8ed70d50516948e84d0018c4367ae20600963bddc0a8b300'
TOP='marble-trial10'
NAME=TOP+'.tar.zst'
FIRMWARE=TARGET+'/vendor/firmware/vpu20_4v.mbn'
VPUDIGEST='62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365'
MAX=16*1024*1024
def encode(obj):return (json.dumps(obj,ensure_ascii=False,sort_keys=True,indent=2)+'\n').encode()
def title(path):return TOP+('' if path=='/' else filename(path))
def profile(d,case):
    host,changes,control=actual(d,case)
    donor=source['inputs'](d)
    abi=json.loads(source['pin'](d/'donor/readback.json',READBACK))
    trees={t['partition']:t for t in abi['parts']}
    paths={};extra={}
    for name,v in host.items():
        keep={k:x for k,x in v.items() if k not in ('inode','nlink')}
        if keep['kind']=='h':
            keep['size']=0;keep['digest']='-'
        paths[name]=dict(keep,owner='sfos')
    need(paths[TARGET]['kind']=='d' and paths[FIRMWARE]['kind']=='f' and paths[FIRMWARE]['digest']==VPUDIGEST,'firmware input')
    replacements=[]
    for part,component in donor.items():
        root=d/'donor'/part
        info=json.loads((root/'report.json').read_text())
        stamp=json.loads(source['pin'](root/'mtimes.json',info['times']))
        need(component.keys()==stamp.keys() and info['sha256']==trees[part]['archive_sha256'],'Android partition metadata')
        prefix=TARGET+'/'+part
        for name,v in component.items():
            p=prefix+('' if name=='.' else name[1:])
            filename(p)
            marker=dict(kind=v['type'],mode=v['mode'],uid=v['uid'],gid=v['gid'],mtime=stamp[name],
                        link=v['target'],xattrs=v['xattrs'],digest=v['sha256'] or '-',owner=part)
            if v['type']!='f':marker['size']=0
            if p in paths:
                before=paths[p]
                need((p==FIRMWARE and before['kind']==marker['kind']=='f' and before['digest']==marker['digest']==VPUDIGEST) or
                    (p in (TARGET+'/vendor',TARGET+'/vendor/firmware') and before['kind']==marker['kind']=='d'),'source conflict '+p)
                replacements.append(p)
            paths[p]=marker
    need(set(replacements)=={TARGET+'/vendor',TARGET+'/vendor/firmware',FIRMWARE},'expected overlap')
    need(all(k in (TARGET+'/vendor',TARGET+'/vendor/firmware',FIRMWARE) or not k.startswith(TARGET+'/') for k in host),'new donor inputs')
    need(paths[TARGET+'/vendor/etc/init/vndservicemanager.rc']['digest']=='d850ff8c245716368f78de579b60dfa49b4b451ed611ed104a66cdd3a04c2b9f','shadowed vendor file')
    need(paths['/usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc']['digest']=='71053a59906dfd3a71613e29173134573a96e2b800876bb788ea82a7cfa74110','separate runtime override')
    for name,entry in paths.items():
        parent=name.rsplit('/',1)[0] or '/'
        need(paths[parent]['kind']=='d','symlink parent '+name)
        if entry['kind']=='h':
            need(paths[entry['link']]['kind']=='f' and name>entry['link'],'hardlink target')
    control.update(overlay_collisions=sorted(replacements),top=TOP,firmware_hash=VPUDIGEST,
                   donor_groups_restored=abi['restored_groups'],donor_attribute_bytes_verified=abi['attrs'],
                   trial_bound=True,booted=False,installable_on_hardware=False)
    return paths,changes,trees,control
def header(name,item):
    info=tarfile.TarInfo(title(name))
    role=item['kind']
    info.type={'f':tarfile.REGTYPE,'l':tarfile.SYMTYPE,'h':tarfile.LNKTYPE,'d':tarfile.DIRTYPE}[role]
    info.size=item['size'];info.uid=item['uid'];info.gid=item['gid'];info.mode=item['mode'];info.mtime=item['mtime']
    info.linkname=title(item['link']) if role=='h' else item['link']
    need(not info.size or role=='f','only files have bytes')
    for k,v in sorted(item['xattrs'].items()):
        need(re.fullmatch(r'(security|system|trusted|user)\.[a-zA-Z0-9_.-]+',k),'xattr name')
        info.pax_headers['SCHILY.xattr.'+k]=bytes.fromhex(v).decode('utf8','surrogateescape')
    return info
class Fingerprint:
    def __init__(self,fp):
        self.f=fp;self.h=hashlib.sha256()
    def read(self,n):
        need(0<=n<=262144,'read limit')
        data=self.f.read(n);self.h.update(data);return data
    def write(self,b):
        self.h.update(b);return self.f.write(b)
    def flush(self):return self.f.flush()
    def seekable(self):return False
    def readable(self):return True
    def tell(self):return self.f.tell()
class Body:
    def __init__(self,fp):self.stream=Fingerprint(fp);self.n=0
    def read(self,n):
        data=self.stream.read(n)
        need(len(data)==n,'truncated stream')
        self.n+=len(data)
        if self.n>=262144:time.sleep(self.n/MAX);self.n=0
        return data
def android(arc,d,tree,part,paths,seen):
    file=d/'donor'/part/'tree.tar.zst'
    need(file.is_file() and not file.is_symlink() and file.stat().st_size==tree['archive_bytes'],'donor size')
    count=0;total=0;checked=set()
    with file.open('rb') as raw:
        encoded=Fingerprint(raw)
        with zstd.ZstdFile(encoded,'rb') as z,tarfile.open(fileobj=z,mode='r|',bufsize=65536) as tar:
            for member in tar:
                p=filename(TARGET+'/'+member.name)
                expected=paths[p]
                need(p not in checked and expected['owner']==part and member.name.split('/')[0]==part,p)
                checked.add(p)
                role='d' if member.isdir() else ('l' if member.issym() else 'f' if member.isfile() else None)
                need((role,member.mode,member.uid,member.gid,member.linkname,member.mtime)==
                     tuple(expected[x] for x in ('kind','mode','uid','gid','link','mtime')),p)
                attrs={k[13:]:v.encode('utf-8','surrogateescape').hex() for k,v in member.pax_headers.items() if k.startswith('SCHILY.xattr.')}
                need(attrs==expected['xattrs'],'Android attrs '+p)
                if role!='f':continue
                need(p not in seen and not member.islnk() and 0<=member.size<=1024**3,'donor file')
                expected['size']=member.size
                with tar.extractfile(member) as source_stream:
                    body=Body(source_stream);arc.addfile(header(p,expected),body)
                need(body.stream.h.hexdigest()==expected['digest'],'Android input '+p)
                count+=1;total+=member.size;seen.add(p)
                if count%1000==0:print('read',part,count,total,file=sys.stderr,flush=True)
        need(not raw.read(1) and encoded.h.hexdigest()==tree['archive_sha256'],'donor compressed bytes')
    need((len(checked),count,total)==(tree['entries'],tree['objects']['f'],tree['bytes']),'donor membership')
def populate(arc,d,paths,changes,trees):
    seen=set()
    for name,v in sorted(paths.items()):
        if v['kind']=='d':
            arc.addfile(header(name,v));seen.add(name)
    index=collections.defaultdict(list)
    for p,v in sorted(paths.items()):
        if v['kind']=='f' and v['owner']=='sfos':index[v['digest']].append(p)
    def write_body(h,b):
        need(h in index and sha(b)==h,'unknown file')
        for p in index[h]:
            record=paths[p]
            need(p not in seen and len(b)==record['size'],'file length')
            arc.addfile(header(p,record),io.BytesIO(b));seen.add(p)
    # The two non-SHA256 package members also travel in the delta.
    for h,b in sorted(changes.items()):
        if h in index:write_body(h,b)
        else:need(h==VPUDIGEST,'unused changes')
    package_stats=fetch(d,set(index)-changes.keys(),write_body)
    print('sfos_and_directories',len(seen),file=sys.stderr,flush=True)
    for part in ('odm','system','vendor'):android(arc,d,trees[part],part,paths,seen)
    for name,v in sorted(paths.items()):
        if v['kind']=='h':need(v['link'] in seen,'missing inode')
        if v['kind'] in ('h','l'):arc.addfile(header(name,v));seen.add(name)
    need(paths.keys()==seen,'incomplete root')
    return package_stats
def construct(d,case,label):
    workspace=scope(d)
    target=workspace/label
    need(re.fullmatch(r'root[0-9]+',label) and not os.path.lexists(target),'new name required')
    need(shutil.disk_usage(d).free>24*1024**3,'available space')
    paths,changes,trees,control=profile(d,case)
    with tempfile.TemporaryDirectory(prefix='.tree-',dir=workspace) as t:
        out=Path(t)/'result';out.mkdir()
        with (out/NAME).open('xb') as file:
            output=Fingerprint(file)
            with zstd.ZstdFile(output,'w',level=1) as z,tarfile.open(fileobj=z,mode='w|',format=tarfile.PAX_FORMAT,
                bufsize=65536,encoding='utf-8',errors='surrogateescape') as arc:
                package_stats=populate(arc,d,paths,changes,trees)
        sizes=collections.Counter(v['kind'] for v in paths.values())
        manifest=json.dumps(paths,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()+b'\n'
        with zstd.ZstdFile(out/'entries.json.zst','wb',level=1) as f:f.write(manifest)
        result=dict(scope='private, unbooted, staged root',selection=case,entries=len(paths),payloads=sizes,
            annotation_count=sum(len(v['xattrs']) for v in paths.values()),archive_bytes=(out/NAME).stat().st_size,
            payload_bytes=sum(v['size'] for v in paths.values()),sha256=output.h.hexdigest(),
            manifest_sha256=sha(manifest),rpm=package_stats,source=control,authorized_for_install=False,
            physical_boot=False,rollback_on_device=False,release_ready=False)
        (out/'report.json').write_bytes(encode(result))
        out.rename(target)
    return result
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==4,'DIR caseN rootN')
    print(encode(construct(Path(sys.argv[1]).resolve(),sys.argv[2],sys.argv[3])).decode(),end='')
