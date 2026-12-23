"""Read just the file table of a pinned local RPM. No unpacking or scriptlets."""
import hashlib,struct,stat
from pathlib import Path

def need(ok,msg):
    if not ok: raise ValueError(str(msg))

def table(fd):
    hdr=fd.read(16)
    need(len(hdr)==16 and hdr[:4]==b'\x8e\xad\xe8\x01','header magic')
    count,size=struct.unpack('>II',hdr[8:])
    need(0<count<4096 and 0<size<8*1024*1024,'table length')
    idx=fd.read(16*count); buf=fd.read(size)
    need(len(idx)==16*count and len(buf)==size,'truncated header')
    tags={tag:(kind,offset,n) for tag,kind,offset,n in struct.iter_unpack('>IIII',idx)}
    need(len(tags)==count,'duplicate tag')
    def values(tag,default=()):
        if tag not in tags:return default
        kind,pos,n=tags[tag]
        need(0<=pos<size and 0<n<200000,'data length')
        if kind in {6,8,9}:
            result=[]
            for _ in range(n):
                end=buf.index(b'\x00',pos)
                result.append(buf[pos:end].decode())
                pos=end+1
            return result
        need(kind in {3,4},'unknown type')
        return struct.unpack_from('>'+str(n)+('H' if kind==3 else 'I'),buf,pos)
    return values,hashlib.sha1(hdr+idx+buf).hexdigest()

def read_package(base,row):
    path=base/row['relative']
    need(not path.is_symlink() and path.resolve().is_relative_to(base.resolve()) and
         path.is_file() and path.stat().st_size==row['bytes'],path)
    with path.open('rb') as fd:
        lead=fd.read(96)
        need(lead[:4]==b'\xed\xab\xee\xdb','not an rpm')
        sig,_=table(fd)
        fd.seek((-fd.tell())%8,1)
        tags,header=table(fd)
    need(sig(269)==[row['header']]==[header],path)
    for key,i in [('name',1000),('arch',1022),('version',1001),('release',1002)]:
        need(tags(i)==[row[key]],row['name']+' '+key)
    need(str(tags(1003,[0])[0])==row['epoch'],'epoch')
    return tags

def files(tags):
    directory=tags(1118)
    names=tags(1117);n=len(names)
    if not n:return
    for idx,name,mode,target,digest,flag in zip(tags(1116),names,tags(1030),tags(1036),tags(1035),tags(1037),strict=True):
        yield directory[idx]+name,mode,target,digest,flag

