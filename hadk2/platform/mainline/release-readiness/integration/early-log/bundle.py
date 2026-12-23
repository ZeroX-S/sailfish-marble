#!/usr/bin/env python3
"""Offline-only FIT pair. Do not install, boot or operate on a device.
Only change the init script and add one static reader inside the ramdisk.
"""
from stage import *
import struct,stat,contextlib,mmap,time,zlib
NEW='bin/marble-window'
def gzip_slow(data):
    # Single worker, modest burst size, no system build tools or VM.
    z=zlib.compressobj(9,zlib.DEFLATED,31)
    parts=[]
    for pos in range(0,len(data),524288):
        parts.append(z.compress(data[pos:pos+524288]))
        time.sleep(.045)
    parts.append(z.flush())
    result=b''.join(parts)
    need(result[:4]==b'\x1f\x8b\x08\x00' and gzip.decompress(result)==data,'gzip')
    return result[:4]+bytes(4)+result[8:9]+b'\xff'+result[10:]
def verify_cpio(old,data,d):
    src=table(old);now=table(data)
    need(len(src)==161 and set(now)-set(src)=={NEW} and len(now)==162,'scope')
    for key,original_record in src.items():
        h,raw,mode=original_record
        if key=='init':
            after,b,m=now[key]
            need(sha(raw)==RESCUE and b==render(d) and mode==m==0o100755,'init')
            need(h[:54]+h[62:]==after[:54]+after[62:],'mode')
        elif key=='TRAILER!!!':need(now[key][0][:124]==h[:124],'trailer')
        else:need(original_record==now[key],key)
    hdr,payload,mode=now[NEW]
    need(sha(payload)==APP and mode==0o100755,'binary or permissions')
    need(int(hdr[22:30],16)==int(hdr[30:38],16)==0 and int(hdr[38:46],16)==1,'ownership')
    need(all(int(hdr[6:14],16)!=int(v[0][6:14],16) for v in src.values()),'inode')
    need(sum(k.endswith('.ko') for k in now)==19 and sha(now['bin/busybox'][1])==BB,'modules')
    need(not any(k.startswith('lab/') or 'dummy_hcd' in k or 'test-id' in k for k in now),'lab material')
def ramdisk(d):
    archive=original(d)
    original_files=table(archive)
    reader=checked(d/'build1/window',APP)
    init=render(d)
    need(init==(d/'staged/init.preview').read_bytes(),'installed preview')
    updated=bytearray()
    def put(h,b):
        updated.extend(h[:54]+f'{len(b):08X}'.encode()+h[62:])
        updated.extend(b);updated.extend(bytes(-len(b)%4))
    for name,(header,body,mode) in original_files.items():
        if name=='TRAILER!!!':
            updated.extend(header[:124]);break
        put(header,init if name=='init' else body)
        if name=='bin/busybox':
            key=NEW.encode()+b'\0'
            item=bytearray(header[:110])
            item[6:14]=b'000000A0'
            item[38:46]=b'00000001'
            item[94:102]=f'{len(key):08X}'.encode()
            item.extend(key);item.extend(bytes(-len(item)%4))
            put(item,reader)
    updated.extend(bytes(-len(updated)%512))
    verify_cpio(archive,bytes(updated),d)
    del original_files
    return gzip_slow(updated)
def rewrite_fit(src,dest,rd,*,expected_init=INIT):
    props=read_fdt(src)
    need(sha(props['/images/ramdisk/data'])==expected_init,'source ramdisk')
    changes=[]
    for key,value in [('data',rd),('hash-1/value',hashlib.sha256(rd).digest())]:
        before=bytes(props['/images/ramdisk/'+key])
        at=span(src,before)
        changes.append((at-8,at+len(before)+(-len(before)%4),
            u32(len(value))+src[at-4:at]+value+bytes(-len(value)%4)))
    h=list(struct.unpack_from('>10I',src))
    end=h[3]+h[8]
    need(h[2]+h[9]==h[3] and not any(src[end:]),'unexpected FIT tail')
    inc=sum(len(b)-(stop-beg) for beg,stop,b in changes)
    h[3]+=inc;h[9]+=inc
    free=len(src)-end-inc
    need(free>0 and h[3]+h[8]+free==h[1],'FIT size')
    with dest.open('xb') as f:
        f.write(struct.pack('>10I',*h))
        next_off=40
        for beg,stop,b in sorted(changes):
            need(next_off<=beg and stop<=end,'overlap')
            f.write(memoryview(src)[next_off:beg]);f.write(b);next_off=stop
        f.write(memoryview(src)[next_off:end])
        f.write(bytes(free))
    return free
def mapped(stack,path):
    f=stack.enter_context(path.open('rb'))
    return stack.enter_context(Mapped(f.fileno(),0,access=mmap.ACCESS_READ))
def compare(old,new):
    a=read_fdt(old);b=read_fdt(new)
    need(len(new)==len(old)==33557032 and a.keys()==b.keys(),'fit length or keys')
    diff=sorted(k for k in b if a[k]!=b[k])
    need(diff==['/images/ramdisk/data','/images/ramdisk/hash-1/value'],'FIT delta')
    for image in ('kernel','ramdisk','fdt'):
        prefix='/images/'+image+'/'
        need(hashlib.sha256(b[prefix+'data']).digest()==b[prefix+'hash-1/value'],image)
    need(sha(b['/images/kernel/data'])==KERNEL and sha(b['/images/fdt/data'])==FDT,'base image and board')
    return diff
def rebuild(d,name):
    need(d.name=='early-log-20261219' and re.fullmatch('bundle[0-9]+',name) and os.getuid()!=0,'workspace')
    base=directory(d);out=d/('.partial-'+name)
    need(not (d/name).exists(),'occupied')
    out.mkdir(mode=0o700)
    initrd=ramdisk(d)
    with contextlib.ExitStack() as stack:
        fit='offline-only.fit.bin';boot='offline-only.boot.bin'
        original_fit=mapped(stack,base/fit)
        original_boot=mapped(stack,base/boot)
        need(sha(original_fit)==FIT and sha(original_boot)==BOOT,'pinned starting pair')
        code,loader_dt=capsule['decode'](original_boot)
        capsule['layout'](code,original_fit,original_boot)
        room=rewrite_fit(original_fit,out/fit,initrd)
        new_fit=mapped(stack,out/fit)
        differences=compare(original_fit,new_fit)
        new_digest=sha(new_fit)
        tag=b'expected_fit_sha='+FIT.encode()+b'\0'
        need(code.count(tag)==1,'paired loader')
        patched=code.replace(tag,b'expected_fit_sha='+new_digest.encode()+b'\0')
        packed=gzip_slow(patched)+loader_dt
        need(len(packed)+PAGE<OFF,'stage capacity')
        with (out/boot).open('xb') as fp:
            fp.write(original_boot[:8]+struct.pack('<I',len(packed))+original_boot[12:PAGE])
            fp.write(packed);fp.write(bytes(OFF-fp.tell()))
            for pos in range(0,len(new_fit),1024*1024):
                fp.write(new_fit[pos:pos+1024*1024]);time.sleep(.025)
            fp.write(bytes(len(original_boot)-fp.tell()))
        transport=mapped(stack,out/boot)
        need(len(transport)==len(original_boot)==34607104,'boot length')
        need(capsule['decode'](transport)==(patched,loader_dt),'U-Boot pin only')
        capsule['layout'](patched,new_fit,transport)
        for a,b in [(code,new_fit),(patched,original_fit)]:
            try:capsule['layout'](a,b,transport)
            except ValueError as err:need(str(err)=='U-Boot digest','unexpected failure')
            else:raise ValueError('mixed pair accepted')
        record=dict(base_boot=BOOT,base_fit=FIT,kernel_gzip=KERNEL,dt=FDT,reader=APP,init=sha(render(d)),
            boot=sha(transport),fit=new_digest,boot_bytes=len(transport),fit_bytes=len(new_fit),remaining_padding=room,
            ramdisk_gzip=sha(initrd),ramdisk_bytes=len(initrd),changed_properties=differences,original_other_files=159,
            modules=19,stale_pairs_refused=2,bootloader_change='expected_fit_sha',bootargs_changed=False,
            charge_branch=True,recovery_unchanged=True,device_booted=False,flashed=False)
    (out/'report.json').write_text(json.dumps(record,indent=2,sort_keys=True)+'\n')
    out.rename(d/name)
    return record
if __name__=='__main__':
    os.umask(0o077)
    print(json.dumps(rebuild(Path(sys.argv[1]).resolve(),sys.argv[2]),indent=2,sort_keys=True))
