#!/usr/bin/env python3
"""Build a private OFFLINE A/B-geometry check only. No partition I/O."""
import gzip, hashlib, json, os, struct, subprocess, runpy, sys, tempfile, zlib
from pathlib import Path
if not __debug__:raise SystemExit('assertions required')
here=Path(__file__).resolve().parent
api=runpy.run_path(str(here.parent/'rebuild/early-modules.py'))
pair=runpy.run_path(str(here.parents[2]/'audio/v9-lifecycle/build-paired-boot.py'))
require=api['require'];sha=api['sha']
PAGE=4096
OFF=0x100000
RELEASE='7.2.8-marble-hadk2'
BASE='93c11e06b0cfc355f733f3c58699d0b99add64d04faeb586ffb1d3ae0eabb1f7'
IMAGE='5a6c14eb70697d5e1483cdae6019ab031ef87d9ce1cf4637161006105478fde0'
def compress(source):
    data=subprocess.run(['7zz','a','-tgzip','-mx=9','-mmt=1','-si','-so','-bd','payload.gz'],input=source,capture_output=True,check=True).stdout
    require(data[:4]==b'\x1f\x8b\x08\x00','gzip stream')
    data=data[:4]+bytes(4)+data[8:]
    require(gzip.decompress(data)==source,'kernel gzip')
    return data
def decode(image):
    require(image[:8]==b'ANDROID!' and struct.unpack_from('<I',image,40)[0]==4,'v4')
    size,rd,_,head=struct.unpack_from('<IIII',image,8)
    require(rd==0 and head==1584 and struct.unpack_from('<I',image,1580)[0]==0,'no front ramdisk or signature')
    require(size+PAGE<OFF and not any(image[PAGE+size:OFF]),'padding')
    stream=zlib.decompressobj(31)
    code=stream.decompress(image[PAGE:PAGE+size])
    dt=stream.unused_data
    require(stream.eof and dt[:4]==b'\xd0\x0d\xfe\xed' and len(dt)==struct.unpack_from('>I',dt,4)[0],'stage 1')
    return code,dt
def layout(binary,fit,whole):
    env=binary.split(b'\0')
    def get(k):
        entries=[e for e in env if e.startswith(k+b'=')]
        require(len(entries)==1,k)
        return entries[0].split(b'=',1)[1]
    blocks=int(get(b'fit_blocks'),16)
    require(blocks==8193 and int(get(b'fit_bytes'),16)==len(fit),'UFS size')
    require(b'boot_a ' in get(b'marble_find_boot') and b'= c000' in get(b'marble_find_boot') and b'= 20106' in get(b'marble_find_boot'),'partition checks')
    require(b'hash sha256' in get(b'marble_verify_fit') and get(b'expected_fit_sha').decode()==sha(fit),'U-Boot digest')
    commands=[]
    reconstructed=bytearray()
    for k in range(0,blocks,1024):
        size=min(blocks-k,1024)
        commands+=[b'setexpr fit_lba ${boot_lba} + %x'%(256+k)]
        if k:commands+=[b'setexpr fit_dst ${fastboot_addr_r} + %x'%(k*PAGE)]
        commands+=[b'scsi read '+(b'${fit_dst}' if k else b'${fastboot_addr_r}')+b' ${fit_lba} %x'%size]
        reconstructed+=whole[OFF+k*PAGE:OFF+(k+size)*PAGE]
    require(get(b'marble_read_fit')==b' && '.join(commands),'read sequence')
    require(len(reconstructed)==blocks*PAGE and reconstructed[:len(fit)]==fit and not any(reconstructed[len(fit):]),'readback')
def build(oldfit,tree,adc,out):
    os.umask(0o077)
    require(not out.exists(),'fresh output directory required')
    old=(oldfit.parent/'boot-audio-v9.img').read_bytes();fit=oldfit.read_bytes()
    require(sha(old)==BASE and old[OFF:OFF+len(fit)]==fit,'paired input')
    code,loader_dt=decode(old);layout(code,fit,old)
    ramdisk,dt,props=api['fit_inputs'](oldfit)
    board=adc.read_bytes()
    require(sha(board)=='3647d16f5b026c2c6058fd3adfc144d9e857e80e7aea5afd6c5cfd9175bc93cb','ADC tree')
    base=props(dt);target=props(board)
    require(all(k in target and bytes(v)==bytes(target[k]) for k,v in base.items()),'existing DT properties changed')
    diff=sorted(target.keys()-base.keys())
    require(len(diff)==12 and all(k.startswith('/soc@0/spmi@c400000/pmic@0/adc@3100/channel@') for k in diff),diff)
    kernel=(tree/'metadata/Image').read_bytes()
    require(sha(kernel)==IMAGE,'unexpected image')
    c=json.loads((tree/'coverage.json').read_text())
    require(c['release']==RELEASE and c['covered']==138,'ABI')
    modules=tree/'lib/modules'/RELEASE
    old_entries={k:(h,b,m) for k,h,b,m in api['entries'](ramdisk)}
    updated={}
    for key in old_entries:
        if not key.endswith('.ko'):continue
        rec=c['by_name'][Path(key).stem.replace('-','_')]
        b=(modules/rec['path']).read_bytes()
        require(sha(b)==rec['sha256'] and api['elf_versions'](b) and RELEASE.encode()+b' ' in b,key)
        updated[key]=b
    require(len(updated)==19,'early module set')
    new=api['rebase'](ramdisk,updated)
    n=0
    for k,h,b,m in api['entries'](new):
        if k=='TRAILER!!!':continue
        oh,ob,om=old_entries[k]
        if k in updated:require(b==updated[k] and h[:54]+h[62:]==oh[:54]+oh[62:],k)
        else:require((oh,ob,om)==(h,b,m),k)
        n+=1
    require(n==len(old_entries)-1==160,'initrd coverage')
    parts={'kernel':compress(kernel),'ramdisk':gzip.compress(new,mtime=0,compresslevel=9),'fdt':board}
    changes={'/images/kernel/description':b'Marble 7.2.8-marble-hadk2\0'}
    for part,data in parts.items():
        key='/images/'+part+'/'
        changes[key+'data']=data;changes[key+'hash-1/value']=hashlib.sha256(data).digest()
    rebuilt=pair['replace_properties'](fit,changes)
    require(len(rebuilt)<=len(fit),('new FIT exceeds fixed UFS envelope',len(rebuilt),len(fit)))
    # FDT totalsize includes optional unused space at the end. Keep the
    # original full byte count, so the loader reads exactly the same blocks.
    length=len(rebuilt)
    rebuilt=rebuilt[:4]+struct.pack('>I',len(fit))+rebuilt[8:]+bytes(len(fit)-length)
    before=props(fit);after=props(rebuilt)
    require(set(before)==set(after) and {k for k in before if before[k]!=after[k]}==set(changes),'FIT deltas')
    for key,b in changes.items():require(bytes(after[key])==b,key)
    require(gzip.decompress(after['/images/kernel/data'])==kernel,'bootable kernel bytes')
    require(gzip.decompress(after['/images/ramdisk/data'])==new,'ramdisk bytes')
    tag=b'expected_fit_sha='+sha(fit).encode()+b'\0'
    require(code.count(tag)==1,'loader digest range')
    idx=code.index(tag)+len('expected_fit_sha=')
    mod=code[:idx]+sha(rebuilt).encode()+code[idx+64:]
    payload=gzip.compress(mod,mtime=0,compresslevel=9)+loader_dt
    header=old[:8]+struct.pack('<I',len(payload))+old[12:PAGE]
    require(PAGE+len(payload)<OFF,'loader size')
    transport=(header+payload).ljust(OFF,b'\0')+rebuilt.ljust(len(old)-OFF,b'\0')
    require(len(transport)==len(old) and decode(transport)==(mod,loader_dt),'boot length/loader')
    layout(mod,rebuilt,transport)
    for bad in [rebuilt[:-1]+bytes([rebuilt[-1]^1]),fit]:
        try:layout(mod,bad,transport)
        except ValueError as e:require(str(e)=='U-Boot digest',e)
        else:raise ValueError('accepted a stale or modified FIT')
    with tempfile.TemporaryDirectory() as t:
        p=Path(t)/'check.itb';p.write_bytes(rebuilt)
        require(subprocess.check_output(['fdtget',p,'/configurations','default'],text=True).strip()=='marble','fdtget')
        out.mkdir()
        # Nonstandard suffix and private permissions discourage accidental use.
        (out/'offline-only.boot.bin').write_bytes(transport)
        (out/'offline-only.fit.bin').write_bytes(rebuilt)
        result=dict(version=RELEASE,kernel_sha256=IMAGE,boot=sha(transport),boot_bytes=len(transport),
            fit=sha(rebuilt),fit_bytes=len(rebuilt),fit_trailing_space=len(rebuilt)-length,
            compressed_kernel_bytes=len(parts['kernel']),dt=sha(board),unchanged_dt=len(base),adc_properties=diff,
            initramfs=sha(parts['ramdisk']),early_modules=len(updated),other_records=n-len(updated),
            loader_change='expected_fit_sha only',blocks=8193,reads=9,offset=OFF,
            tampered_or_old_refused=2,real_boot=False,flash=False)
        (out/'report.json').write_text(json.dumps(result,indent=2)+'\n')
        print(json.dumps(result,sort_keys=True))
if __name__=='__main__':build(*map(Path,sys.argv[1:]))
