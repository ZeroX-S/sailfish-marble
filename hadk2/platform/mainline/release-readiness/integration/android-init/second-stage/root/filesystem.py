"""Unprivileged, unmounted ext4 rehearsal of a pinned subset of the combined root.
The disk file is always newly created and removed. No device or mountpoint arguments.
"""
from subset import select,scope,json,sys,os,zstd,sha,base64,need,Path,TOP,encode,title
import tempfile,stat,struct,re,subprocess,collections,shutil,hashlib,time
BIN=Path('/opt/homebrew/opt/e2fsprogs/sbin')
def acl_bytes(buf):
    """Map the kernel's v2 ACL to both the libext2fs view and the v1 on-disk form."""
    need(buf[:4]==struct.pack('<I',2) and len(buf)>4 and len(buf)%8==4,'POSIX ACL')
    verbose=bytearray(buf[:4])
    raw=bytearray(struct.pack('<I',1))
    for tag,bits,who in struct.iter_unpack('<HHI',buf[4:]):
        need(bits<=7 and tag in (1,2,4,8,16,32),'ACL tag')
        raw.extend(struct.pack('<HH',tag,bits))
        if tag in (2,8):
            need(who!=0xffffffff,'named ACL owner')
            raw.extend(struct.pack('<I',who))
        else:
            need(who==0xffffffff,'unnamed ACL owner')
            who=0
        verbose.extend(struct.pack('<HHI',tag,bits,who))
    return bytes(verbose),bytes(raw)

def check(d):
    t=scope(d)
    info,nodes=select(d)
    raw=(t/'selection.json.zst').read_bytes()
    payload=json.loads(zstd.decompress(raw))
    source=json.loads((t/'projected.json').read_text())
    need(sha(raw)==source['sample'] and source['archive']==info['sha256'],'selected bytes')
    need(payload.keys()=={p for p,v in nodes.items() if v['kind']=='f'},'files')
    need(shutil.disk_usage(t).free>8*1024**3 and os.getuid()!=0,'space or uid')
    allow=r'[a-zA-Z0-9@,+/._:=()%[\]-]+'
    def target(p):
        s='/'+title(p)
        need(re.fullmatch(allow,s) and s.startswith('/'+TOP) and p in nodes,p)
        return s
    def role(v):return 'f' if v['kind']=='h' else v['kind']
    listing=collections.defaultdict(set)
    for k,v in nodes.items():
        if k!='/':listing[k.rsplit('/',1)[0] or '/'].add(k)
    with tempfile.TemporaryDirectory(dir=t,prefix='.bootfs-') as work:
        folder=Path(work)
        disk=folder/'test.ext4'
        with disk.open('xb') as f:f.truncate(64*1024**2)
        ident=disk.lstat()
        def guard():
            st=disk.lstat()
            need(st.st_dev==ident.st_dev and st.st_ino==ident.st_ino and st.st_mode&0o077==0 and
                 stat.S_ISREG(st.st_mode) and st.st_size==ident.st_size and st.st_nlink==1 and
                 disk.resolve()==disk and folder.parent==t and st.st_uid==os.getuid(),'test image')
        def call(tool,*args,batch=None):
            guard()
            proc=subprocess.run(['nice','-n','19',BIN/tool,*args,disk.name],cwd=folder,
                timeout=20,capture_output=True,input=batch)
            guard()
            need(proc.returncode==0,(tool,proc.stdout[-240:],proc.stderr[:250]))
            if tool=='debugfs':need(re.fullmatch(b'debugfs [^\n]+\n',proc.stderr),str(proc.stderr[:360]))
            return proc.stdout
        def invoke(commands,writing=False,record=False):
            opts=['-z','before.undo'] if record else []
            out=call('debugfs','-w' if writing else '-c',*opts,'-f','-',batch=('\n'.join(commands)+'\n').encode())
            parts=out.split(b'debugfs: ')
            need((not parts[0] or (record and b'e2undo before.undo test.ext4' in parts[0])) and len(parts)==len(commands)+1,('command framing',parts[0][:200]))
            values=[]
            for c,p in zip(commands,parts[1:],strict=True):
                line,ret=p.split(b'\n',1)
                need(line==c.encode(),'command echo')
                if writing:
                    if c.startswith('write '):need(re.fullmatch(rb'Allocated inode: \d+\n',ret),'new inode')
                    elif c.startswith(('rm ','rmdir ')):need(ret in (b'',b'\n'),c)
                    else:need(not ret,c+' '+str(ret[:100]))
                values.append(ret)
            return values
        def free():
            with disk.open('rb') as f:
                f.seek(1024);data=f.read(256)
            need(data[56:58]==b'\x53\xef' and struct.unpack_from('<I',data,24)[0]==2,'ext4 header')
            return struct.unpack_from('<II',data,12)
        def fsck():
            msg=call('e2fsck','-fn')
            need(b'Pass 5:' in msg and b'errors' not in msg.lower(),'consistency')
        def disk_hash():
            guard()
            h=hashlib.sha256()
            with disk.open('rb') as f:
                while buf:=f.read(524288):
                    h.update(buf)
                    time.sleep(.01)
            return h.digest()
        call('mke2fs','-t','ext4','-q','-m','0','-I','256','-b','4096','-N','1024','-E','nodiscard')
        keep=b'existing-boot-marker\n'
        (folder/'marker').write_bytes(keep)
        invoke(['write marker /unchanged'],True)
        fsck();pre=free()
        before=invoke(['ls -p /'])[0]
        original=disk_hash()
        commands=[];hard=[];stamps=[];attrs=0
        for i,(p,v) in enumerate(nodes.items()):
            path=target(p)
            kind=v['kind']
            if kind=='d':
                commands.append('mkdir '+path)
            elif kind=='h':
                dst=target(v['link'])
                need(nodes[v['link']]['kind']=='f' and p=='/bin/gawk-3.1.5','hardlink')
                hard+=['link '+dst+' '+path,'sif '+dst+' links_count 2']
                continue
            elif kind=='l':
                need(re.fullmatch(allow,v['link']) and not v['link'].startswith('-'),'link')
                commands.append('symlink '+path+' '+v['link'])
            else:
                body=base64.b64decode(payload[p],validate=True)
                need(sha(body)==v['digest'] and len(body)==v['size'],'file content')
                with (folder/f'f{i}').open('xb') as f:f.write(body)
                commands.append(f'write f{i} '+path)
            bits={'d':stat.S_IFDIR,'f':stat.S_IFREG,'l':stat.S_IFLNK}[kind]
            commands.extend([f'sif {path} mode 0{bits|v["mode"]:o}',f'sif {path} uid {v["uid"]}',f'sif {path} gid {v["gid"]}'])
            for name,data in v['xattrs'].items():
                need(name in ('security.capability','security.selinux','system.posix_acl_access','system.posix_acl_default'),'attribute')
                with (folder/f'x{attrs}').open('xb') as f:f.write(bytes.fromhex(data))
                commands.append(f'ea_set -f x{attrs} {path} {name}');attrs+=1
            stamps.append(f'sif {path} mtime @{v["mtime"]}')
        invoke(commands+hard+stamps,True,record=True);fsck()
        post=free()
        dirs=[p for p,v in nodes.items() if v['kind']=='d']
        items=invoke(['ls -p '+target(k) for k in dirs])
        got={}
        for parent,data in zip(dirs,items,strict=True):
            contained=set()
            for line in data.decode().splitlines():
                if not line:continue
                inode,mode,uid,gid,tail,size=re.fullmatch(r'/(\d+)/([0-7]+)/(\d+)/(\d+)/([^/]+)/(\d*)/',line).groups()
                if tail=='..':continue
                key=parent if tail=='.' else parent.rstrip('/')+'/'+tail
                if tail!='.':contained.add(key)
                elif key in got:need(got[key]==inode,'directory')
                got[key]=inode
                v=nodes[key];mode=int(mode,8)
                kind={stat.S_IFDIR:'d',stat.S_IFREG:'f',stat.S_IFLNK:'l'}[stat.S_IFMT(mode)]
                need((kind,stat.S_IMODE(mode),int(uid),int(gid))==(role(v),v['mode'],v['uid'],v['gid']),key)
            need(contained==listing[parent],parent)
        need(got.keys()==nodes.keys() and len(set(got.values()))==len(nodes)-1,'membership')
        need(got['/bin/gawk-3.1.5']==got['/bin/gawk'],'inode relationship')
        props=invoke(['stat <'+got[p]+'>' for p in nodes])
        lists=invoke(['ea_list <'+got[p]+'>' for p in nodes])
        checked=acl_count=0
        for (p,v),data,keys in zip(nodes.items(),props,lists,strict=True):
            sec,ns=re.findall(rb'^\s*mtime: 0x([0-9a-f]+):([0-9a-f]+) ',data,re.M)[0]
            need((int(sec,16),int(ns,16))==(v['mtime'],0),'mtime '+p)
            inode='<'+got[p]+'>'
            actual=re.findall(r'^  ([a-z_.]+) \(\d+\)',keys.decode(),re.M)
            need(sorted(actual)==sorted(v['xattrs']),'keys '+p)
            for k,h in v['xattrs'].items():
                row=invoke(['ea_get -x '+inode+' '+k])[0]
                seen=bytes.fromhex(row.decode().split(' = ',1)[1])
                if k.startswith('system.posix_acl_'):
                    expected,on_disk=acl_bytes(bytes.fromhex(h))
                    raw_row=invoke(['ea_get -r -x '+inode+' '+k])[0]
                    need(bytes.fromhex(raw_row.decode().split(' = ',1)[1])==on_disk,'disk ACL')
                    need(seen==expected,'libext2fs ACL')
                    acl_count+=1
                else:need(seen.hex()==h,'xattr '+k)
            if v['kind']=='l':
                if b'Fast link dest:' in data:
                    link,=re.findall(rb'^Fast link dest: "(.*)"$',data,re.M)
                else:link=call('debugfs','-c','-R','cat '+inode)
                need(link==v['link'].encode(),'link '+p)
            if v['kind']=='f':
                b=call('debugfs','-c','-R','cat '+inode)
                need(sha(b)==v['digest'],'read '+p);checked+=len(b)
        need(source['payload_bytes']==checked and pre[1]-post[1]==len(nodes)-1,'coverage')
        # Revert the transaction itself. Manual debugfs unlink leaks the
        # external ACL blocks in this fixture even after removing the xattrs.
        undo=folder/'before.undo'
        guard()
        need(undo.is_file() and undo.resolve()==undo and undo.stat().st_nlink==1 and
             undo.stat().st_uid==os.getuid() and 0<undo.stat().st_size<disk.stat().st_size,'undo')
        undo_bytes=undo.stat().st_size
        call('e2undo',undo.name)
        fsck()
        exact=disk_hash()==original
        need(exact,'whole ext4 fixture changed after undo')
        need(invoke(['ls -p /'])[0]==before and call('debugfs','-c','-R','cat /unchanged')==keep and free()==pre,'rollback')
        guard()
    need(not os.path.lexists(work),'leftover')
    need(acl_count==2,'ACL pair')
    return dict(source=info['sha256'],selection=source['sample'],acl_pairs=acl_count,types=collections.Counter(v['kind'] for v in nodes.values()),
        entries=len(nodes),data_bytes=checked,attrs=attrs,allocated_bytes=(pre[0]-post[0])*4096,fsck_runs=3,
        original_marker=True,original_root_listing=True,free_blocks_restored=True,free_inodes_restored=True,
        private_disk_removed=True,undo_bytes=undo_bytes,whole_fixture_identical=exact,physical_install=False,complete_root=False,physical_rollback=False)
if __name__=='__main__':
    os.umask(0o077);print(encode(check(Path(sys.argv[1]).resolve())).decode(),end='')
