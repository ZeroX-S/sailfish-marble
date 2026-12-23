#!/usr/bin/env python3
"""Read only AArch64 ELF section metadata. Never execute the input files."""
import struct,json,sys,subprocess
from pathlib import Path
from headers import check
from policy import CANDIDATE,ORIGINAL,sha

def inspect(elf,candidate=False):
    check(elf[:7]==b'\x7fELF\x02\x01\x01' and struct.unpack_from('<HH',elf,16)==(3 if candidate else 2,183),'ELF64 AArch64 PIE or EXEC')
    at,=struct.unpack_from('<Q',elf,40)
    stride,count,strings=struct.unpack_from('<HHH',elf,58)
    check(0<strings<count and stride==64 and at+count*stride<=len(elf),'sections')
    sections=[struct.unpack_from('<IIQQQQIIQQ',elf,at+i*stride) for i in range(count)]
    def read(h):
        data=elf[h[4]:h[4]+h[5]]
        check(len(data)==h[5],'section')
        return data
    def string(data,offset):return data[offset:data.index(b'\0',offset)].decode()
    label=read(sections[strings])
    data={string(label,h[0]):h for h in sections}
    symbols=data['.dynsym']
    check(symbols[9]==24 and data['.dynstr']==sections[symbols[6]],'dynamic table')
    names=read(data['.dynstr'])
    exports={};imports=set();indices=[]
    for index,info,vis,ndx,value,size in struct.iter_unpack('<IBBHQQ',read(symbols)):
        indices.append(string(names,index))
        if not index:continue
        name=string(names,index)
        if not ndx:imports.add(name);continue
        if info>>4 not in (1,2) or (vis&3) not in (0,3):continue
        check(name not in exports,name)
        exports[name]=(info,vis,None if (info&15)==2 else size)
    need=[];bind_now=False
    for tag,value in struct.iter_unpack('<qQ',read(data['.dynamic'])):
        check(tag not in (15,22,29),'rpath, textrel or runpath')
        if tag==1:need.append(string(names,value))
        if tag==24 or (tag==30 and value&8) or (tag==0x6ffffffb and value&1):bind_now=True
    check(exports and imports and need and (not candidate or bind_now),'dynamic requirements')
    rela=data['.rela.dyn']
    check(sections[rela[6]]==symbols and rela[9]==24,'dynamic relocations')
    copies={indices[info>>32] for _,info,_ in struct.iter_unpack('<QQq',read(rela)) if info&0xffffffff==1024}
    return exports,imports,need,copies
def compare(d):
    old=d.parent/'board-packages-20261219/inputs/adaptation-marble-halium-official-std-0.1-19.aarch64.rpm'
    before=subprocess.check_output(['bsdtar','-xOf',old,'./usr/libexec/marble-official/mce/mce'],timeout=4)
    after=(d/'build14/mce-private').read_bytes()
    check(sha(before)==ORIGINAL and sha(after)==CANDIDATE,'MCE inputs')
    a,u,l,copies=inspect(before)
    b,v,m,remaining=inspect(after,True)
    check(sorted(l)==sorted(m),'shared libraries')
    check(len(copies)==14 and copies==a.keys()-b.keys() and copies<=v and not remaining,'COPY relocations')
    check(len(b)==460 and all(a.get(k)==x for k,x in b.items()),'exports')
    return dict(exports_before=len(a),exports_after=len(b),libraries=m,import_changes=[sorted(u-v),sorted(v-u)],
                copy_relocations_changed_to_imports=sorted(copies),symbols_preserved=len(b),
                original=sha(before),candidate=sha(after),function_sizes_excluded=True)
if __name__=='__main__':
    print(json.dumps(compare(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
