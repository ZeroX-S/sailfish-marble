#!/usr/bin/env python3
"""Independent libarchive streaming readback. No file is extracted or run."""
from pathlib import Path
from compression import zstd
import sys,os,re,runpy,collections,hashlib,time,json,ctypes as c,ctypes.util,stat
from reference import sha,pin,need,TAGS,TALLY
src=Path(__file__).resolve().parent
package=runpy.run_path(str(src/'donor-package.py'))
CAP=131072
MAX=18*1024*1024
V=c.c_void_p;I=c.c_int;S=c.c_char_p;L=c.c_int64;Z=c.c_size_t;P=c.POINTER
READ=c.CFUNCTYPE(c.c_ssize_t,V,V,P(V))
lib=c.CDLL(c.util.find_library('archive'))
def fn(n,ret=I,args=(V,)):
    v=getattr(lib,'archive_'+n);v.argtypes=args;v.restype=ret;return v
new=fn('read_new',V,())
free=fn('read_free')
enable=fn('read_support_format_tar')
uncompressed=fn('read_support_filter_none')
start=fn('read_open',I,(V,V,V,READ,V))
advance=fn('read_next_header',I,(V,P(V)))
read=fn('read_data',c.c_ssize_t,(V,V,Z))
stats=[fn('entry_'+k,L if k!='mode' else c.c_uint) for k in ['uid','gid','mtime','size','mode']]
name=fn('entry_pathname',S)
target=fn('entry_symlink',S)
hardlink=fn('entry_hardlink',S)
count=fn('entry_xattr_reset')
attr=fn('entry_xattr_next',I,(V,P(S),P(V),P(Z)))
version=fn('version_string',S,())
def attrs(entry):
    result={}
    n=count(entry)
    need(n in (1,2),'xattr count '+str(n))
    for _ in range(n):
        k=S();buf=V();size=Z()
        need(attr(entry,c.byref(k),c.byref(buf),c.byref(size))==0 and k.value and buf.value and 0<size.value<256,'xattr reading')
        key=k.value.decode('ascii')
        need(key not in result,'duplicate attribute')
        result[key]=c.string_at(buf,size.value).hex()
    return result
def body(a,entry,part,remaining,target_attrs,key):
    raw=name(entry).decode('utf-8')
    path=raw.removesuffix('/')
    need(path in remaining and not hardlink(entry),'unexpected or duplicate path '+path)
    rec=remaining.pop(path)
    uid,gid,mtime,size,mode=[f(entry) for f in stats]
    role={stat.S_IFREG:'f',stat.S_IFDIR:'d',stat.S_IFLNK:'l'}.get(stat.S_IFMT(mode))
    need((uid,gid,mtime,stat.S_IMODE(mode),role)==(rec['uid'],rec['gid'],target_attrs[path],rec['mode'],rec['type']),'metadata '+path)
    dest=target(entry)
    need((dest.decode() if dest else '')==rec['target'],'link '+path)
    flags=attrs(entry)
    need(flags==rec['xattrs'],'attribute mismatch '+path)
    result=hashlib.sha256()
    total=0
    while True:
        length=read(a,key,CAP)
        if length==0:break
        need(0<length<=CAP,'bad read')
        result.update(memoryview(key).cast('B')[:length]);total+=length
        if total%(2*1024*1024)==0:time.sleep(.012)
    if role=='f':need(result.hexdigest()==rec['sha256'] and size==total,'content mismatch '+path)
    else:need(total==0,'nonregular payload')
    return total,role,len(flags),rec['group_changed']
def verify(d,part,spec):
    path=d/'donor'/part
    report=json.loads((path/'report.json').read_text())
    dates=json.loads(pin(path/'mtimes.json',report['times']))
    remaining={package['packed'](part,k):r for k,r in spec.items()}
    timestamps={package['packed'](part,k):v for k,v in dates.items()}
    need(remaining.keys()==timestamps.keys(),'timestamps')
    file=path/'tree.tar.zst'
    need(file.is_file() and not file.is_symlink() and file.stat().st_mode&0o077==0 and
         file.stat().st_size==report['compressed'],'private file')
    archive=new();need(archive,'archive')
    try:
        need(enable(archive)==0 and uncompressed(archive)==0,'native archive support')
        compressed=hashlib.sha256()
        class Input:
            def __init__(self,source):self.source=source
            def read(self,n=-1):
                need(0<=n<=262144,'read bound')
                b=self.source.read(n)
                compressed.update(b)
                return b
            def seekable(self):return False
            def readable(self):return True
        with file.open('rb') as raw,zstd.ZstdFile(Input(raw),'rb') as f:
            buffer=c.create_string_buffer(CAP)
            dest=c.create_string_buffer(CAP)
            flags=0;repaired=0;total=0;cache=[];types=collections.Counter()
            @READ
            def callback(a,ctx,p):
                try:
                    n=f.readinto(buffer)
                    if n:
                        p[0]=c.addressof(buffer)
                        time.sleep(n/MAX)
                    return n
                except Exception as exc:
                    cache.append(type(exc).__name__);return -1
            need(start(archive,None,None,callback,None)==0,'open')
            handle=V()
            while True:
                code=advance(archive,c.byref(handle))
                if code==1:break
                need(code==0 and handle.value and not cache,'header')
                size,role,n,fixed=body(archive,handle,part,remaining,timestamps,dest)
                flags+=n;total+=size;repaired+=fixed;types[role]+=1
                if (len(spec)-len(remaining))%1000==0:print(part,len(spec)-len(remaining),total,file=sys.stderr,flush=True)
            pad=f.read(10241)
            need(not remaining and not any(pad) and len(pad)<=10240 and not raw.read(1) and not cache,'missing entries or trailing stream')
        need(compressed.hexdigest()==report['sha256'] and total==report['bytes'],'archive totals')
        need((types['f'],sum(types.values()),flags)==TALLY[part] and types['l']==report['links'] and repaired==report['symlink_groups_recovered'],'counts')
    finally:
        need(free(archive)==0,'close')
    return dict(partition=part,entries=len(spec),objects=dict(types),attrs=flags,restored_groups=repaired,bytes=total,
                archive_sha256=report['sha256'],archive_bytes=report['compressed'],all_fields_match=True)
def proof(d,parts):
    expected=package['inputs'](d)
    records=[verify(d,k,expected[k]) for k in parts]
    result={field:sum(item[field] for item in records) for field in ('entries','attrs','restored_groups','bytes','archive_bytes')}
    result.update(reader=version().decode(),parts=records,files=sum(item['objects']['f'] for item in records),
                  signed=False,extraction_proven=False,installed_on_phone=False,production_source_changed=False)
    return result
if __name__=='__main__':
    os.umask(0o077)
    parts=sys.argv[2:] or TAGS
    need(set(parts)<=set(TAGS) and len(set(parts))==len(parts),'parts')
    print(json.dumps(proof(Path(sys.argv[1]).resolve(),parts),indent=2,sort_keys=True))
