#!/usr/bin/env python3
"""Private overlay-only derivative of p4. No deployment, module builds or flashing."""
from pathlib import Path
import gzip,json,sys,hashlib,mmap,struct,runpy,os,contextlib
from adc import derive,check,sha,read_fdt,here
capsule=runpy.run_path(str(here.parents[2]/'kernel/transport/capsule.py'))
PAGE=capsule['PAGE'];OFF=capsule['OFF']
FIT='375653947765819056739d28cefb3f35252ce797278bc9b28fd2a184ba7396ee'
BOOT='bc10b58e86a7365926b76b9b2d183c8d486e694d5674e4cf08de936497a32593'
INIT='27a2cdfa4bba27f693a54c9dce4c2107124025f9008e449f5173f28785641502'
FDT='50749bf65d95789b75759ab6bd720d7b8aba8cbaebe0f6d26ba3b460526595e1'
class Mapped(mmap.mmap):
    def index(self,ch,offset):
        pos=self.find(bytes([ch]),offset)
        if pos<0:raise ValueError('unterminated property')
        return pos

def u32(n):return struct.pack('>I',n)
def span(blob,part):
    p=blob.find(part)
    check(p>=12 and blob.find(part,p+1)<0,'unique field')
    check(blob[p-12:p-4]==u32(3)+u32(len(part)),'FDT property')
    return p
def replace(old,fresh,raw):
    fields=read_fdt(old)
    changes=[]
    for key,data in [('data',raw),('hash-1/value',hashlib.sha256(raw).digest())]:
        orig=bytes(fields['/images/fdt/'+key])
        pos=span(old,orig)
        changes.append((pos-8,pos+len(orig)+(-len(orig)%4),u32(len(data))+old[pos-4:pos]+data+bytes(-len(data)%4)))
    check(sha(fields['/images/fdt/data'])=='3647d16f5b026c2c6058fd3adfc144d9e857e80e7aea5afd6c5cfd9175bc93cb','base tree')
    h=list(struct.unpack_from('>10I',old))
    used=h[3]+h[8]
    check(h[2]+h[9]==h[3] and not any(old[used:]),'FDT trailing region')
    delta=sum(len(b)-(end-beg) for beg,end,b in changes)
    h[3]+=delta;h[9]+=delta
    padding=len(old)-used-delta
    check(0<padding and h[3]+h[8]+padding==h[1],'FDT capacity')
    with fresh.open('xb') as dest:
        dest.write(struct.pack('>10I',*h))
        at=40
        for start,end,body in sorted(changes):
            check(at<=start and end<=used,'range')
            dest.write(memoryview(old)[at:start]);dest.write(body)
            at=end
        dest.write(memoryview(old)[at:used])
        dest.write(bytes(padding))
    return padding

def build(d,name):
    check(name in ('trial1','trial2'),'new directory')
    base=d.parent/'usb-lab-20261219-rollback/p4'
    out=d/('adc-'+name)
    check(not out.exists(),'existing test')
    report=derive(d,False)
    raw=(d/'offline-12-inputs.dtb').read_bytes()
    check(sha(raw)==FDT==report['candidate_board_sha256'],'new board pin')
    check(not report['adc_tm_changed'] and not report['thresholds_changed'],'thermal policy')
    final=out
    out=d/('.partial-adc-'+name)
    out.mkdir(mode=0o700)
    filename=out/'offline-only.fit.bin'
    transport=out/'offline-only.boot.bin'
    with contextlib.ExitStack() as stack:
        def mapped(p):
            fd=stack.enter_context(p.open('rb'))
            return stack.enter_context(Mapped(fd.fileno(),0,access=mmap.ACCESS_READ))
        original=mapped(base/'offline-only.fit.bin')
        old=mapped(base/'offline-only.boot.bin')
        check(sha(original)==FIT and sha(old)==BOOT,'P4 provenance')
        check(memoryview(old)[OFF:OFF+len(original)]==memoryview(original),'embedded FIT')
        code,board=capsule['decode'](old)
        padding=replace(original,filename,raw)
        fit=mapped(filename)
        check(len(fit)==len(original)==33557032,'image length')
        before=read_fdt(original);after=read_fdt(fit)
        delta=sorted(k for k in before if before[k]!=after[k])
        check(before.keys()==after.keys() and delta==['/images/fdt/data','/images/fdt/hash-1/value'],'unexpected FIT fields')
        for part in ('kernel','ramdisk','fdt'):
            path='/images/'+part+'/'
            check(hashlib.sha256(after[path+'data']).digest()==after[path+'hash-1/value'],part)
        check(after['/images/fdt/data']==raw and sha(after['/images/ramdisk/data'])==INIT,'rescue or board')
        kernel=sha(after['/images/kernel/data'])
        del after,before
        new=sha(fit)
        marker=b'expected_fit_sha='+FIT.encode()+b'\0'
        check(code.count(marker)==1,'loader fit pin')
        patched=code.replace(marker,b'expected_fit_sha='+new.encode()+b'\0')
        payload=gzip.compress(patched,mtime=0,compresslevel=9)+board
        check(len(payload)+PAGE<OFF,'first stage size')
        with transport.open('xb') as fd:
            fd.write(old[:8]+struct.pack('<I',len(payload))+old[12:PAGE])
            fd.write(payload);fd.write(bytes(OFF-fd.tell()));fd.write(fit)
            fd.write(bytes(len(old)-fd.tell()))
        now=mapped(transport)
        check(capsule['decode'](now)==(patched,board) and len(now)==len(old)==34607104,'loader or outer length')
        capsule['layout'](patched,fit,now)
        # Check digest refusal before any board UFS read could be attempted.
        for loader,test in [(code,fit),(patched,original)]:
            try:capsule['layout'](loader,test,now)
            except ValueError as e:check(str(e)=='U-Boot digest','unexpected rejection')
            else:raise ValueError('stale pair passed')
        result=dict(version='7.2.8-marble-hadk2',base=BOOT,fit=new,boot=sha(now),dt=FDT,kernel_gzip=kernel,
                    ramdisk=INIT,fit_changes=delta,fit_bytes=len(fit),boot_bytes=len(now),padding=padding,
                    blocks=8193,reads=9,original_rescue=True,stale_combinations_rejected=2,
                    bootloader_change='expected_fit_sha',power_policy_changed=False,phone_boot=False,flashed=False)
    check(not final.exists(),'occupied output')
    out.rename(final)
    return result
if __name__=='__main__':
    os.umask(0o077)
    result=build(Path(sys.argv[1]).resolve(),sys.argv[2])
    print(json.dumps(result,indent=2,sort_keys=True))

