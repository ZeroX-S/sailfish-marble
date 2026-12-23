"""Compare the display plugin's exported ABI and dynamic dependencies."""
from pathlib import Path
import hashlib,struct,sys,json
from live import need,sha
def inspect(b):
    need(b[:7]==b'\x7fELF\x02\x01\x01' and struct.unpack_from('<HH',b,16)==(3,183),'ELF for phone')
    off,=struct.unpack_from('<Q',b,40)
    size,n,s=struct.unpack_from('<HHH',b,58)
    need(size==64 and 0<s<n,'section table')
    sections=[struct.unpack_from('<IIQQQQIIQQ',b,off+size*i) for i in range(n)]
    def bits(k):
        o,z=sections[k][4:6]
        need(o+z<=len(b),'boundary')
        return b[o:o+z]
    def string(buf,index):return buf[index:buf.index(b'\0',index)].decode()
    names={string(bits(s),h[0]):i for i,h in enumerate(sections)}
    sym=names['.dynsym']
    labels=bits(sections[sym][6]);exp={};imp=set();libs=[];now=False
    for k,typ,vis,i,v,z in struct.iter_unpack('<IBBHQQ',bits(sym)):
        if not k:continue
        label=string(labels,k)
        if not i:imp.add(label)
        elif typ>>4 in (1,2) and vis&3 in (0,3):exp[label]=(typ,vis,z if typ&15!=2 else 0)
    for k,v in struct.iter_unpack('<qQ',bits(names['.dynamic'])):
        need(k not in (15,22,29),'unexpected path or text relocation')
        if k==1:libs.append(string(labels,v))
        if k==24 or (k==30 and v&8) or (k==0x6ffffffb and v&1):now=True
    return exp,imp,libs,now
def compare(d):
    old=(d/'display-original.so').read_bytes()
    need(sha(old)=='75952acfab7ee45073b491775511756a33e68efb854f7c6dd87eecf867200f96','original')
    current=(d/'display1/display.so').read_bytes()
    need(sha(current)=='cf66b2a0dec88b72131f7ac84cf0fdc25af8aca3a402170bb2192b909591bcb8','candidate')
    a,b,l,n=inspect(old);x,y,z,ready=inspect(current)
    return dict(old=sha(old),candidate=sha(current),same_exports=a==x,old_exports=a,current_exports=x,libs=l,same_libs=l==z,added=sorted(y-b),removed=sorted(b-y),bind_now=ready)
if __name__=='__main__':print(json.dumps(compare(Path(sys.argv[1])),indent=2,sort_keys=True))
