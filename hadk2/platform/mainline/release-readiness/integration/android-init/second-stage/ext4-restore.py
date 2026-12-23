#!/usr/bin/env python3
"""Private ext4 installation rehearsal. Only newly created, unmounted regular
files below the evidence directory are ever opened for writing. No target API.
"""
from pathlib import Path
import sys,os,struct,hashlib,re,time,json,shutil,tempfile,stat,tarfile,subprocess,runpy
from compression import zstd
import reference
from reference import need,sha,pin,TAGS,TALLY
src=Path(__file__).resolve().parent
donor=runpy.run_path(str(src/'donor-package.py'))
BIND='7904cfca5812618b8ed70d50516948e84d0018c4367ae20600963bddc0a8b300'
BIN=Path('/opt/homebrew/opt/e2fsprogs/sbin')
RATE=16*1024*1024
PRIVATE='/var/lib/marble-halium/partitions/'
BOUNDS={'odm':(48,768),'vendor':(3032,6660),'system':(576,3712)}
def plain(s):
    need(re.fullmatch(r'[A-Za-z0-9_+.,:/%()@=\[\]-]+',s) and not s.startswith('-'),'unsupported character')
    return s
def room(d):
    need(shutil.disk_usage(d).free>24*1024**3,'workspace free space')
def cycle(d,name,records,root):
    mb,count=BOUNDS[name]
    image=root/'trial.ext4'
    with image.open('xb') as f:f.truncate(mb*1024*1024)
    info=image.lstat()
    def guard():
        now=image.lstat()
        need(now.st_dev==info.st_dev and now.st_ino==info.st_ino and now.st_size==info.st_size
             and stat.S_ISREG(now.st_mode) and now.st_nlink==1 and now.st_uid==os.getuid() and now.st_mode&0o077==0 and
             not image.is_symlink() and image==image.resolve() and root.parent==d and root.name.startswith('.restore-'),'unmounted private image')
    def call(tool,args,commands=None):
        guard()
        cmd=['nice','-n','19',BIN/tool,*args,image.name]
        if commands:batch=('\n'.join(commands)+'\n').encode()
        else:batch=None
        r=subprocess.run(cmd,cwd=root,capture_output=True,input=batch,timeout=54)
        need(r.returncode==0,(tool,r.returncode,r.stderr[:210],r.stdout[-240:]))
        guard()
        if tool=='debugfs':
            need(re.fullmatch(rb'debugfs [^\n]+\n',r.stderr),'ext4 '+str(r.stderr[:190]))
            if commands:
                parts=r.stdout.split(b'debugfs: ')
                need(len(parts)==len(commands)+1 and not parts[0],'reader framing')
                data=[]
                for c,raw in zip(commands,parts[1:],strict=True):
                    line,payload=raw.split(b'\n',1)
                    need(line==c.encode(),'command coverage')
                    data.append(payload)
                return data
        return r.stdout
    def write(commands):
        outputs=call('debugfs',['-w','-f','-'],commands)
        for cmd,result in zip(commands,outputs,strict=True):
            if cmd.startswith('write '):need(re.fullmatch(rb'Allocated inode: \d+\n',result),'write')
            else:need(not result,'write result '+cmd[:44]+' '+str(result[:65]))
    def read(commands):
        # The read helper is only ever asked for inode addresses from this image.
        for cmd in commands:
            need(re.fullmatch(r'(?:ls -p|ea_list|ea_get -x|stat) (?:<\d+>|/var/lib/marble-halium/partitions/(?:odm|system|vendor))(?: security[.](?:capability|selinux))?',cmd),'read shape')
        return call('debugfs',['-c','-f','-'],commands)
    def freeblocks():
        with image.open('rb') as f:
            f.seek(1024);hdr=f.read(1024)
            need(hdr[56:58]==b'\x53\xef' and struct.unpack_from('<I',hdr,24)[0]==2,'ext4')
            return struct.unpack_from('<I',hdr,12)[0]
    call('mke2fs',['-q','-t','ext4','-m','0','-I','256','-b','4096','-N',str(count),'-O','^has_journal','-E','nodiscard'])
    write(['mkdir /var','mkdir /var/lib','mkdir /var/lib/marble-halium','mkdir /var/lib/marble-halium/partitions'])
    free=freeblocks()
    specs=donor['inputs'](d)[name]
    package=d/'donor'/name
    expected=records[name]
    file=package/'tree.tar.zst'
    need(file.is_file() and not file.is_symlink() and file.stat().st_size==expected['archive_bytes'],'package')
    report=json.loads((package/'report.json').read_text())
    stamps=json.loads(pin(package/'mtimes.json',report['times']))
    need(stamps.keys()==specs.keys(),'timestamps')
    attrs={}
    # No target pathname becomes a host pathname. Use anonymous numbered
    # scratch files, owner-only, and validated names within the new disk image.
    work=[];temporary=[];seen=set()
    live=0;written=0;regular=0;changes=0
    def commit():
        nonlocal live
        if not work:return
        write(work)
        for scratch in temporary:scratch.unlink()
        temporary.clear();work.clear();live=0
        room(d)
        time.sleep(.03)
    def target(k):
        return plain(PRIVATE+donor['packed'](name,k))
    class Compressed:
        def __init__(self,f):self.f=f;self.sum=hashlib.sha256()
        def read(self,n):
            need(0<=n<=262144,'size')
            b=self.f.read(n);self.sum.update(b);return b
        def seekable(self):return False
        def readable(self):return True
    with file.open('rb') as raw:
        inp=Compressed(raw)
        with zstd.ZstdFile(inp,'rb') as z,tarfile.open(fileobj=z,mode='r|',bufsize=65536,encoding='utf-8',errors='surrogateescape') as tar:
            for idx,entry in enumerate(tar):
                k='.' if entry.name==name else './'+entry.name.removeprefix(name+'/')
                need(k not in seen and k in specs and entry.name==donor['packed'](name,k),'unexpected name')
                node=specs[k];dst=target(k)
                if k!='.':need(k.rsplit('/',1)[0] in seen,'missing parent')
                seen.add(k)
                role='d' if entry.isdir() else 'l' if entry.issym() else 'f' if entry.isfile() else None
                need((entry.uid,entry.gid,entry.mode,entry.mtime,role,entry.linkname)==
                    (node['uid'],node['gid'],node['mode'],stamps[k],node['type'],node['target']),'attributes '+k)
                if role=='d':
                    work.append('mkdir '+dst)
                elif role=='l':
                    work.append('symlink '+dst+' '+plain(entry.linkname))
                else:
                    scratch=root/f'src{idx}'
                    need(0<=entry.size<=1024**3,'file size')
                    if entry.size+live>32*1024**2:commit()
                    digest=hashlib.sha256()
                    with scratch.open('xb') as output,tar.extractfile(entry) as reader:
                        while block:=reader.read(262144):
                            digest.update(block);output.write(block)
                            written+=len(block);live+=len(block)
                            time.sleep(len(block)/RATE)
                    need(digest.hexdigest()==node['sha256'] and scratch.stat().st_size==entry.size,'file '+k)
                    temporary.append(scratch)
                    work.append('write '+scratch.name+' '+dst)
                    regular+=1
                bits={'d':stat.S_IFDIR,'l':stat.S_IFLNK,'f':stat.S_IFREG}[role]
                fields=dict(mode='0'+format(bits|entry.mode,'o'),uid=entry.uid,gid=entry.gid)
                for key,value in fields.items():work.append(f'sif {dst} {key} {value}')
                xattrs={key[len('SCHILY.xattr.'):]:v.encode('utf-8','surrogateescape') for key,v in entry.pax_headers.items() if key.startswith('SCHILY.xattr.')}
                need({k:v.hex() for k,v in xattrs.items()}==node['xattrs'],'attribute bytes '+k)
                for key,data in xattrs.items():
                    need(key in ('security.selinux','security.capability'),'name')
                    if data not in attrs:
                        where=root/('x'+str(len(attrs)))
                        with where.open('xb') as x:x.write(data)
                        attrs[data]=where.name
                    work.append('ea_set -f '+attrs[data]+' '+dst+' '+key)
                    changes+=1
                if len(work)>=540:commit()
                if (idx+1)%1000==0:print('stored',name,idx+1,written,file=sys.stderr,flush=True)
            commit()
        need(not raw.read(1) and inp.sum.hexdigest()==expected['archive_sha256'],'container digest')
    need((regular,len(seen),changes)==TALLY[name] and written==expected['bytes'],'population')
    keys=sorted(specs)
    for i in range(0,len(keys),200):
        write(['sif '+target(p)+' mtime @'+str(stamps[p]) for p in keys[i:i+200]])
        time.sleep(.035)
    check=call('e2fsck',['-f','-n']).decode()
    need('Pass 5:' in check and 'errors' not in check.lower(),'fsck')
    # Read all the new inodes by walking their parents, independently of
    # the archive order. Exit on extra or missing names, modes or ownership.
    metadata=reference.table((d/'source2'/(name+'.copy.meta')).read_bytes())
    origread,origin=reference.reader,reference.BASE
    try:
        reference.reader,reference.BASE=read,PRIVATE
        tree=reference.read_inodes(name,metadata)
        actual=reference.read_attrs(tree)
    finally:
        reference.reader,reference.BASE=origread,origin
    need(all(actual[k]==specs[k]['xattrs'] for k in keys),'filesystem attribute mismatch')
    small=large=0
    for i in range(0,len(keys),96):
        seq=keys[i:i+96]
        data=read([f'stat <{tree[k]}>' for k in seq])
        for key,raw in zip(seq,data,strict=True):
            token,=re.findall(rb'^\s*mtime: 0x([0-9a-f]+:[0-9a-f]+) ',raw,re.M)
            sec,nsec=(int(x,16) for x in token.split(b':'))
            need((sec,nsec)==(stamps[key],0),'mtime '+key)
            if specs[key]['type']!='l':continue
            want=specs[key]['target'].encode()
            if b'Fast link dest:' in raw:
                found,=re.findall(rb'^Fast link dest: "(.*)"$',raw,re.M);small+=1
            else:
                found=call('debugfs',['-c','-R','cat <'+tree[key]+'>']);large+=1
            need(found==want,'bad link '+key)
        time.sleep(.03)
    # Inode content is compared byte-for-byte by hash, with no extraction.
    sized=[k for k in keys if specs[k]['type']=='f']
    consumed=0
    for idx in range(0,len(sized),90):
        group=sized[idx:idx+90]
        requests=[f'cat <{tree[k]}>\n'.encode() for k in group]
        lengths=[]
        for b in read([f'stat <{tree[k]}>' for k in group]):
            lengths.append(int(re.search(rb'Project:\s*\d+\s+Size:\s*(\d+)',b)[1]))
        guard()
        with subprocess.Popen(['nice','-n','19',BIN/'debugfs','-c','-f','-',image.name],cwd=root,
            stdout=subprocess.PIPE,stderr=subprocess.PIPE,stdin=subprocess.PIPE) as proc:
            try:
                proc.stdin.write(b''.join(requests));proc.stdin.close()
                for key,length,command in zip(group,lengths,requests,strict=True):
                    need(proc.stdout.readline(99)==b'debugfs: '+command,'inode framing')
                    h=hashlib.sha256()
                    while length:
                        n=min(262144,length);item=proc.stdout.read(n)
                        need(n==len(item),'short inode read')
                        length-=n;consumed+=n;h.update(item)
                        time.sleep(n/RATE)
                    need(h.hexdigest()==specs[key]['sha256'],'disk content '+key)
                need(not proc.stdout.read(1) and proc.wait(timeout=6)==0 and re.fullmatch(rb'debugfs [^\n]+\n',proc.stderr.read()),'file reader')
            finally:
                if proc.poll() is None:proc.terminate()
        if idx%900==0:print('verified',name,idx,consumed,file=sys.stderr,flush=True)
    guard()
    need(written==consumed and small+large==expected['objects'].get('l',0),'readback size')
    return dict(partition=name,files=regular,entries=len(tree),written_and_read=written,xattrs=changes,
        fast_symlinks=small,block_symlinks=large,stamp_checks=len(stamps),source=expected['archive_sha256'],
        added_ext4_bytes=(free-freeblocks())*4096,fsck_exit=0,fsck_passes=5,object_modes='exact',phone_io=False)
def verify(d,part):
    need(os.getuid()!=0 and d.stat().st_mode&0o077==0 and d.name=='halium-loops-20261219' and part in TAGS,'input')
    room(d)
    records={item['partition']:item for item in json.loads(pin(d/'donor/readback.json',BIND))['parts']}
    with tempfile.TemporaryDirectory(dir=d,prefix='.restore-') as folder:
        result=cycle(d,part,records,Path(folder))
    need(not os.path.lexists(folder),'cleanup')
    result.update(new_file_removed=True,device_changed=False,physical_install_accepted=False)
    return result
if __name__=='__main__':
    os.umask(0o077);print(json.dumps(verify(Path(sys.argv[1]).resolve(),sys.argv[2]),indent=2,sort_keys=True))
