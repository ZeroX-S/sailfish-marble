"""Use only the exported numeric brightness writer in the verified MCE file."""
import sys,struct,hashlib,subprocess
from pathlib import Path
def offset(elf):
    phoff,shoff=struct.unpack_from('<QQ',elf,32)
    ps,pn,ss,sn=struct.unpack_from('<HHHH',elf,54)
    assert ps==56 and ss==64
    ph=[struct.unpack_from('<IIQQQQQQ',elf,phoff+i*ps) for i in range(pn)]
    sh=[struct.unpack_from('<IIQQQQIIQQ',elf,shoff+i*ss) for i in range(sn)]
    dyn,=[x for x in sh if x[1]==11]
    string=sh[dyn[6]];names=elf[string[4]:string[4]+string[5]]
    for n,info,vis,ndx,addr,size in struct.iter_unpack('<IBBHQQ',elf[dyn[4]:dyn[4]+dyn[5]]):
        if names[n:names.index(b'\0',n)]!=b'mce_write_number_string_to_file':continue
        assert ndx and (info&15)==2 and size>8
        off,=[addr-va+o for k,flags,o,va,_,length,_,_ in ph if k==1 and (flags&1) and va<=addr and addr+size<=va+length]
        assert off%4==0
        return hex(off)
    raise ValueError('unavailable')
def pin(w):
    old=subprocess.check_output(['bsdtar','-xOf',w/'board-packages-20261219/inputs/adaptation-marble-halium-official-std-0.1-19.aarch64.rpm','./usr/libexec/marble-official/mce/mce'])
    assert hashlib.sha256(old).hexdigest()=='0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e'
    return offset(old)
if __name__=='__main__':print(pin(Path(sys.argv[1])))
