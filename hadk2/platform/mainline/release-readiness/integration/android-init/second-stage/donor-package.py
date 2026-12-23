#!/usr/bin/env python3
"""Bundle the verified Android trees as private Linux PAX inputs.
Read a stopped build instance, never mount, boot or unpack onto a live system.
"""
import sys,os,json,time,re,io,contextlib,hashlib,subprocess,tempfile,tarfile,shutil,stat,base64
from pathlib import Path
from compression import zstd
from reference import sha,need,pin,table,identity,debugfs,disk,OFFSET,reader,TAGS,BASE,TALLY
REF='fb76424337953e4f1a8cf76d13c9d6904a9749fe3e96278c43724e2868738d45'
PHONE='e089019f1e8dcc1de685a04520709db304b83fdc1d261634f79beed65832ee1e'
META='05e8a35d3b2780e3de7ac534846add26617a8c6bf8a8664c6539cf012b82631a'
SOURCE='/var/lib/marble-halium/partitions/'
RATE=12*1024*1024
CAP=128*1024
def inputs(d):
    need(d.name=='halium-loops-20261219' and os.getuid()!=0 and d.stat().st_mode&0o077==0,'private material')
    refs=d/'source2'
    summary=json.loads(pin(refs/'report.json',REF))
    from_phone=pin(d/'verify-source-20261220-045355.log',PHONE).decode()
    snapshot=pin(d/'base-meta-20261220-045546.log',META).decode()
    need('active_policy=absent' in snapshot and 'temporary=removed' in from_phone,'mount cleanup')
    allrows={}
    for part in TAGS:
        def source(ext):
            file=part+'.'+ext
            return pin(refs/file,summary['manifests'][file])
        orig=table(source('meta'))
        metadata=table(source('copy.meta'))
        attrs=json.loads(pin(refs/(part+'.xattrs.json'),summary['files'][part]['sha256']))
        sums=source('sha256')
        files={k:h for h,k in [line.split('  ',1) for line in sums.decode().splitlines()]}
        need(set(files)=={k for k,v in metadata.items() if v[0]=='f'} and
             'content='+part+'|sha='+sha(sums)+'|' in from_phone,'content drift')
        native=base64.b64decode(snapshot.split('metadata_start='+part+'\n')[1].split('metadata_end=')[0])
        need('meta='+part+'|sha='+sha(native)+'|' in from_phone,'handoff')
        seen=table(native)
        need(orig.keys()==metadata.keys()==attrs.keys()==seen.keys(),'membership')
        result={}
        for path,row in sorted(metadata.items()):
            t,mode,u,g,k,link=row
            need(orig[path]==row or (t=='l' and mode=='777' and orig[path][2:]==row[2:] and orig[path][0]==t),'mode')
            need(k==path and (t=='l')==bool(link) and (k=='.' or not set(k.split('/')[1:])&{'.','..',''}),'entry')
            if k!='.':need(metadata[k.rsplit('/',1)[0]][0]=='d','parent')
            if seen[k]!=row:
                need(t=='l' and seen[k][3]=='0' and g=='2000' and seen[k][:3]+seen[k][4:]==row[:3]+row[4:],'other drift')
            need(set(attrs[k]) in ({'security.selinux'},{'security.selinux','security.capability'}),'attribute')
            result[path]=dict(type=t,mode=int(mode,8),uid=int(u),gid=int(g),target=link,sha256=files.get(k),
                 xattrs=attrs[k],group_changed=g!=seen[k][3],mode_normalized=orig[k][1]!=mode)
        need(sum(x['group_changed'] for x in result.values())==dict(odm=0,system=214,vendor=189)[part],'group discrepancy')
        allrows[part]=result
    return allrows
def listing(part,rows):
    pending={'.'};inodes={}
    for layer in range(32):
        paths=sorted(pending)
        if not paths:break
        pending=set()
        jobs=['ls -p '+(BASE+part if k=='.' else '<'+inodes[k]+'>') for k in paths]
        for parent,entries in zip(paths,reader(jobs),strict=True):
            for line in entries.decode().splitlines():
                if not line:continue
                match=re.fullmatch(r'/(\d+)/([0-7]+)/(\d+)/(\d+)/([^/]+)/(\d*)/',line)
                need(match,'directory syntax')
                ino,raw,u,g,k,size=match.groups()
                if k=='..':continue
                if k=='.':
                    if parent=='.':inodes[parent]=ino
                    need(inodes[parent]==ino,'directory self')
                    path=parent
                else:
                    path=parent+'/'+k
                    need(path in rows and path not in inodes,'unknown child')
                    inodes[path]=ino
                    if rows[path]['type']=='d':pending.add(path)
                v=rows[path];m=int(raw,8)
                need((int(u),int(g),stat.S_IMODE(m),stat.S_IFMT(m))==
                    (v['uid'],v['gid'],v['mode'],{'f':stat.S_IFREG,'l':stat.S_IFLNK,'d':stat.S_IFDIR}[v['type']]),'changed source')
                if v['type']=='f':v['size']=int(size)
    need(rows.keys()==inodes.keys() and len(set(inodes.values()))==len(rows),'file identity')
    keys=sorted(rows)
    for i in range(0,len(keys),96):
        seq=keys[i:i+96]
        for p,data in zip(seq,reader(['stat <'+inodes[k]+'>' for k in seq]),strict=True):
            token,=re.findall(rb'^\s*mtime: 0x([0-9a-f]+:[0-9a-f]+) ',data,re.M)
            sec,nsec=(int(x,16) for x in token.split(b':'))
            need(nsec==0 and 946684800<=sec<=2000000000,'unrecognized source timestamp '+p+' '+str(sec))
            rows[p]['mtime']=sec
        time.sleep(.012)
    return inodes
class Reader:
    def __init__(self,stream,count,pace):
        self.f=stream;self.left=count;self.pace=pace;self.h=hashlib.sha256()
    def read(self,n):
        need(0<=n<=CAP and n<=self.left,'stream bound')
        b=self.f.read(n)
        need(len(b)==n,'truncated')
        self.h.update(b);self.left-=n
        self.pace.consume(n)
        return b
class Pace:
    def __init__(self):self.total=0;self.t=time.monotonic();self.batch=0
    def consume(self,size):
        self.total+=size;self.batch+=size
        if self.batch>=CAP:
            remaining=self.batch/RATE-(time.monotonic()-self.t)
            if remaining>0:time.sleep(remaining)
            self.batch=0;self.t=time.monotonic()
class Output:
    def __init__(self,f):self.f=f;self.h=hashlib.sha256()
    def write(self,data):self.h.update(data);return self.f.write(data)
    def flush(self):return self.f.flush()
    def tell(self):return self.f.tell()
def packed(part,k):return part if k=='.' else part+'/'+k[2:]
def store(archive,part,key,item,source=None):
    t=tarfile.TarInfo(packed(part,key))
    t.type={'f':tarfile.REGTYPE,'l':tarfile.SYMTYPE,'d':tarfile.DIRTYPE}[item['type']]
    t.size=item.get('size',0);t.uid=item['uid'];t.gid=item['gid'];t.mode=item['mode']
    t.mtime=item['mtime'];t.linkname=item['target']
    for k,v in sorted(item['xattrs'].items()):
        t.pax_headers['SCHILY.xattr.'+k]=bytes.fromhex(v).decode('utf-8','surrogateescape')
    archive.addfile(t,source)
    if source:need(source.left==0 and source.h.hexdigest()==item['sha256'],'source digest '+part+'/'+key)
def stage(d,part,dest):
    snapshot=identity()
    rows=inputs(d)[part]
    need(shutil.disk_usage(d).free>24*1024**3,'local disk space')
    coords=listing(part,rows)
    need(identity()==snapshot,'changed VM')
    normal=[k for k,v in rows.items() if v['type']=='f']
    pace=Pace()
    print('donor='+part+'|files='+str(len(normal))+'|rate_limit='+str(RATE),flush=True)
    with (dest/'tree.tar.zst').open('xb') as sink:
        out=Output(sink)
        with zstd.ZstdFile(out,'w',level=1) as z,tarfile.open(fileobj=z,mode='w|',format=tarfile.PAX_FORMAT,bufsize=65536) as tar:
            # No descendants of links. Emit symlinks last.
            for key,item in rows.items():
                if item['type']=='d':store(tar,part,key,item)
            for i in range(0,len(normal),64):
                seq=normal[i:i+64]
                if i%640==0:
                    need(identity()==snapshot and shutil.disk_usage(d).free>24*1024**3,'storage changed')
                    print('batch='+str(i)+'|bytes='+str(pace.total),flush=True)
                batch=[f'cat <{coords[k]}>\n'.encode() for k in seq]
                args=['nice','-n','19',str(debugfs),'-c','-f','-',str(disk)+'?offset='+str(OFFSET)]
                with subprocess.Popen(args,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE) as proc:
                    try:
                        proc.stdin.write(b''.join(batch));proc.stdin.close()
                        for k,command in zip(seq,batch,strict=True):
                            need(proc.stdout.readline(99)==b'debugfs: '+command,'stream framing')
                            read=Reader(proc.stdout,rows[k]['size'],pace)
                            store(tar,part,k,rows[k],read)
                        need(proc.stdout.read(1)==b'' and proc.wait(timeout=5)==0 and re.fullmatch(rb'debugfs [^\n]+\n',proc.stderr.read()),'reader')
                    finally:
                        if proc.poll() is None:proc.terminate()
            for key,item in rows.items():
                if item['type']=='l':store(tar,part,key,item)
    need(identity()==snapshot,'builder state')
    dates={k:v['mtime'] for k,v in rows.items()}
    timefile=(json.dumps(dates,sort_keys=True,separators=(',',':'))+'\n').encode()
    (dest/'mtimes.json').write_bytes(timefile)
    info=dict(part=part,entries=len(rows),bytes=pace.total,compressed=(dest/'tree.tar.zst').stat().st_size,sha256=out.h.hexdigest(),times=sha(timefile),
              links=sum(r['type']=='l' for r in rows.values()),files=len(normal),labels=len(rows),
              caps=sum('security.capability' in v['xattrs'] for v in rows.values()),symlink_groups_recovered=sum(x['group_changed'] for x in rows.values()),
              image_content_verified=True,device_install=False,private=True)
    need((info['files'],info['entries'],info['labels']+info['caps'])==TALLY[part],'counts')
    (dest/'report.json').write_text(json.dumps(info,sort_keys=True,indent=2)+'\n')
    return info
def create(d,name):
    need(name in TAGS and not os.path.lexists(d/'donor'/name),'private output')
    (d/'donor').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.android-',dir=d/'donor') as tmp:
        path=Path(tmp)/name;path.mkdir()
        rec=stage(d,name,path)
        path.rename(d/'donor'/name)
    return rec
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==4 and sys.argv[2]=='--assemble','--assemble PART')
    print(json.dumps(create(Path(sys.argv[1]).resolve(),sys.argv[3]),sort_keys=True,indent=2))
