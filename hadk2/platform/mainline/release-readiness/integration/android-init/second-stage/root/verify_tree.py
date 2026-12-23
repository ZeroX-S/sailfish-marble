#!/usr/bin/env python3
"""Read back the entire private candidate with libarchive. No extraction, keys or device access."""
import sys,os,time,hashlib,re,ctypes as c,stat,collections,json,runpy
from pathlib import Path
from compression import zstd
from combine import profile,TOP,NAME,scope,need,filename,here,sha,encode,Fingerprint
reader=runpy.run_path(str(here.parent/'donor-readback.py'))
MAX=18*1024*1024

def attributes(handle):
    result={}
    rows=reader['count'](handle)
    need(0<=rows<32,'attribute number')
    for _ in range(rows):
        field=c.c_char_p();ptr=c.c_void_p();sz=c.c_size_t()
        need(reader['attr'](handle,c.byref(field),c.byref(ptr),c.byref(sz))==0 and field.value and sz.value<16384,'attribute data')
        key=field.value.decode('ascii')
        need(key not in result,'duplicate xattr')
        result[key]=c.string_at(ptr,sz.value).hex() if sz.value else ''
    return result

def validate(d,label):
    need(re.fullmatch('root[0-9]+',label),'name')
    directory=scope(d)/label
    need(directory.resolve()==directory and directory.is_dir() and directory.stat().st_mode&0o077==0,'private folder')
    report=json.loads((directory/'report.json').read_text())
    path=directory/NAME
    for f in (path,directory/'entries.json.zst'):
        need(not f.is_symlink() and f.is_file() and f.stat().st_mode&0o077==0,'archive file')
    raw=zstd.decompress((directory/'entries.json.zst').read_bytes())
    need(sha(raw)==report['manifest_sha256'] and path.stat().st_size==report['archive_bytes'],'manifest selection')
    paths=json.loads(raw)
    del raw
    expected,changed,trees,control=profile(d,report['selection'])
    need(control==report['source'] and expected.keys()==paths.keys(),'record and source relationship')
    for k,item in paths.items():
        a=expected[k]
        if 'size' not in a:
            need(a['owner']!='sfos' and a['kind']=='f' and 0<=item['size']<1024**3,'firmware size')
            a['size']=item['size']
        need(item==a,'mismatched member '+k)
    del expected,changed
    counts=collections.Counter();owners=collections.Counter();sums=collections.Counter()
    total=0;extended=0;all_inodes=set()
    ar=reader['new']()
    need(ar and reader['enable'](ar)==0 and reader['uncompressed'](ar)==0,'archive reader')
    try:
        with path.open('rb') as raw:
            media=Fingerprint(raw)
            with zstd.ZstdFile(media,'rb') as decoded:
                buffer=c.create_string_buffer(262144)
                chunk=c.create_string_buffer(262144)
                flags=[]
                @reader['READ']
                def source(state,context,loc):
                    try:
                        n=decoded.readinto(buffer)
                        if n:
                            loc[0]=c.addressof(buffer)
                            time.sleep(n/MAX)
                        return n
                    except Exception as exc:
                        flags.append(type(exc).__name__);return -1
                need(reader['start'](ar,None,None,source,None)==0,'stream')
                handle=c.c_void_p()
                while True:
                    rc=reader['advance'](ar,c.byref(handle))
                    if rc==1:break
                    need(rc==0 and handle.value and not flags,'header')
                    n=reader['name'](handle).decode().removesuffix('/')
                    need(n==TOP or n.startswith(TOP+'/'),'unscoped path')
                    name=filename(n[len(TOP):] or '/')
                    need(name not in all_inodes and name in paths,'extra or duplicate path')
                    parent=name.rsplit('/',1)[0] or '/'
                    need(name=='/' or (parent in all_inodes and paths[parent]['kind']=='d'),'indirect parent')
                    item=paths[name]
                    uid,gid,stamp,size,mode=[f(handle) for f in reader['stats']]
                    hard=reader['hardlink'](handle)
                    target=reader['target'](handle)
                    if hard:
                        need(not target and hard.decode().startswith(TOP+'/'),'hardlink')
                        dest=filename(hard.decode()[len(TOP):])
                        need(dest in all_inodes and paths[dest]['kind']=='f','missing primary')
                        role='h'
                    else:
                        role={stat.S_IFREG:'f',stat.S_IFDIR:'d',stat.S_IFLNK:'l'}.get(stat.S_IFMT(mode))
                        dest=target.decode() if target else ''
                    facts=dict(kind=role,mode=stat.S_IMODE(mode),uid=uid,gid=gid,mtime=stamp,link=dest,size=size)
                    need(all(item[key]==v for key,v in facts.items()),'metadata '+name+' '+str(facts))
                    attr=attributes(handle)
                    need(attr==item['xattrs'],'extended attribute '+name)
                    extended+=len(attr)
                    n=0;check=hashlib.sha256()
                    while True:
                        length=reader['read'](ar,chunk,len(chunk))
                        if not length:break
                        need(0<length<=len(chunk) and n+length<=size,'payload extent')
                        check.update(memoryview(chunk).cast('B')[:length]);n+=length
                    need(n==size and (check.hexdigest() if role=='f' else '-')==item['digest'],'payload checksum '+name)
                    counts[role]+=1;owners[item['owner']]+=1
                    total+=n;sums[item['owner']]+=n;all_inodes.add(name)
                    if len(all_inodes)%5000==0:print('checked',len(all_inodes),total,file=sys.stderr,flush=True)
                padding=decoded.read(10241)
                need(not flags and len(padding)<=10240 and not any(padding) and not raw.read(1),'padding')
            need(media.h.hexdigest()==report['sha256'],'archive checksum')
    finally:
        need(reader['free'](ar)==0,'reader cleanup')
    need(paths.keys()==all_inodes and total==report['payload_bytes'] and len(all_inodes)==report['entries'] and
         extended==report['annotation_count'] and counts==report['payloads'],'unverified member')
    for n in trees:need(sums[n]==trees[n]['bytes'] and owners[n]==trees[n]['entries'],'donor coverage '+n)
    return dict(reader=reader['version']().decode(),archive=report['sha256'],archive_bytes=path.stat().st_size,
        paths=len(all_inodes),types=dict(counts),owners=dict(owners),payload_bytes=dict(sums),attributes=extended,
        selection=report['selection'],hardware_kernel_modules=control['linux_modules'],audio=control['audio'],
        has_volatile_guard=True,inactive_system=True,physical_install=False,physical_boot=False,release_accepted=False)
if __name__=='__main__':
    os.umask(0o077)
    print(encode(validate(Path(sys.argv[1]).resolve(),sys.argv[2])).decode(),end='')
