"""Resolve selected file bytes against pinned local RPM payloads.
This module never extracts RPM paths or runs a package script on the workstation.
"""
from pathlib import Path
from compression import zstd
import hashlib,stat,gzip,lzma,io,sys,re,os,time,collections,json
from layout_data import sha,need,records,assemble,filename
from rpmfiles import table
CHUNK=262144

def read(f,n):
    need(0<=n<=CHUNK,'cpio read size')
    data=f.read(n)
    need(len(data)==n,'truncated RPM file')
    return data
def walk(f):
    while True:
        raw=read(f,110)
        need(raw[:6] in (b'070701',b'070702') and re.fullmatch(b'[0-9a-fA-F]+',raw[6:]),'newc header')
        v=[int(raw[6+i*8:14+i*8],16) for i in range(13)]
        mode,size,length,links=v[1],v[6],v[11],v[4]
        need(1<length<4096 and size<260*1024*1024,'file bounds')
        name=read(f,length)
        need(name[-1]==0 and b'\0' not in name[:-1] and not read(f,-(length+110)%4).strip(b'\0'),'newc name')
        name=name[:-1].decode()
        if name=='TRAILER!!!':
            need(not size and not f.read(4097).strip(b'\0') and not f.read(1),'trailer')
            break
        need(name.startswith('./'),'package path')
        yield filename(name[1:]),mode,size,links
        need(not read(f,-size%4).strip(b'\0'),'cpio alignment')
def rpm(d,item,want,publish):
    path=d.parent/item['relative']
    need(path.resolve()==path and path.is_relative_to(d.parent) and path.is_file() and path.stat().st_size==item['bytes']<70*1024*1024,'source')
    raw=path.read_bytes()
    need(sha(raw)==item['sha256'] and raw[:4]==b'\xed\xab\xee\xdb','RPM digest')
    f=io.BytesIO(raw)
    f.seek(96)
    sig,_=table(f)
    f.seek(-f.tell()%8,1)
    tags,h=table(f)
    need([h]==sig(269)==[item['header']] and tags(1000)==[item['name']] and tags(1124)==['cpio'],'header')
    types={'zstd':zstd.ZstdFile,'gzip':gzip.GzipFile,'xz':lzma.LZMAFile}
    encoding=tags(1125)[0]
    opener=types[encoding]
    unpacked=(opener(fileobj=f,mode='rb') if encoding=='gzip' else opener(f,'rb'))
    expected={k:(mode,digest) for k,mode,target,digest,flags in assemble.rpm_files(tags) if stat.S_ISREG(mode) and not flags&64}
    visited=set()
    with unpacked as stream:
        for k,mode,size,links in walk(stream):
            ref=None
            if stat.S_ISREG(mode):
                need(k in expected and k not in visited,'unlisted member')
                visited.add(k)
                ref=expected[k][1]
            take=ref in want and (size>0 or ref==sha(b''))
            if take:
                buffer=io.BytesIO()
                left=size
                while left:
                    block=read(stream,min(CHUNK,left))
                    buffer.write(block);left-=len(block)
                need(sha(buffer.getbuffer())==ref,'payload '+k)
                publish(ref,buffer.getvalue())
                want.remove(ref)
            else:
                left=size
                while left:left-=len(read(stream,min(CHUNK,left)))
    need(visited==expected.keys(),'missing regular file from archive')
    return len(visited)
def fetch(d,wanted,write):
    packages=records(d)
    need(len(packages)==795,'coverage')
    remaining=set(wanted)
    selected=0;checked=0
    for i,item in enumerate(packages):
        n=rpm(d,item,remaining,write)
        selected+=1;checked+=n
        time.sleep(max(.01,item['bytes']/24000000))
        if (i+1)%160==0:print('source_packages',i+1,'remaining',len(remaining),file=sys.stderr,flush=True)
    need(not remaining,'unresolved file bodies '+str(len(remaining)))
    return dict(rpm_count=selected,regular_file_records=checked,unique_digests=len(wanted))
if __name__=='__main__':
    from capture import content
    root=Path(sys.argv[1]).resolve()
    known=set(content(root).decode().splitlines())
    print(json.dumps(fetch(root,known,lambda h,b:None),sort_keys=True))
