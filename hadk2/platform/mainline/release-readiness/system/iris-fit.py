"""Check image bounds from the vendor ELF header and the active DT region.
No firmware data or streams required. Aligned to qcom_mdt_get_size and
qcom_mdt_bins_are_split in Linux 7.2.8.
"""
import sys, struct, json
from pathlib import Path

def verify(lines):
    length=int(lines[1].split('=')[1])
    hdr=bytes.fromhex(lines[2])
    assert hdr[:7]==b'\x7fELF\x01\x01\x01' and len(hdr)==52
    offset,=struct.unpack_from('<I',hdr,28)
    sz,entry,n=struct.unpack_from('<HHH',hdr,40)
    assert offset==sz==52 and entry==32 and 0<n<=64
    rows=list(struct.iter_unpack('<8I',bytes.fromhex(lines[3])))
    assert len(rows)==n and sz+entry*n<=length
    assert lines[4]=='qcom,sm8450-iris' and lines[-1].startswith('reg=')
    base,capacity=struct.unpack('>QQ',bytes.fromhex(lines[-1][4:]))
    assert all(off+cnt<=length for _,off,_,_,cnt,*_ in rows if cnt)
    assert any(flags&0x7000000==0x2000000 and cnt for _,_,_,_,cnt,mem,flags,_ in rows)
    load=[p for p in rows if p[0]==1 and p[6]&0x7000000!=0x2000000 and p[5]]
    assert load and all(p[4]<=p[5] for p in load)
    low=min(p[3] for p in load)
    end=(max(p[3]+p[5] for p in load)+4095)&~4095
    reloc=any(p[6] & 0x8000000 for p in load)
    assert 0 < end-low <= capacity
    assert reloc or (base<=low and end<=base+capacity)
    return dict(bytes=length,headers=n,load_segments=len(load),split_required=False,
                region=hex(base),capacity=capacity,required=end-low,relocatable=reloc,
                hardware_init_tested=False)

if __name__=='__main__':
    if not __debug__: sys.exit('Run without -O')
    print(json.dumps(verify(Path(sys.argv[1]).read_text().splitlines()), indent=2))
