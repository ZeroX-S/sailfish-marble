"""Reversible derivative of an engineering pair. Offline files only.
The embedded reader addresses the measured A geometry. Never install this.
"""
import contextlib, gzip, struct, tempfile
from derive import cmdline, payload, render, INIT, BASE_BOARD
from material import *
from bundle import (capsule, read_fdt, span, u32, mapped, OFF, PAGE, gzip_slow, table as cpio, KERNEL, APP, BB)
from unpack import PAIR, IMAGE

FITFILE='offline-only.fit.bin'
BOOTFILE='offline-only.boot.bin'
OLD_LOADER='7dc40de01e1ce0bcdc48138e755b2d13232dbd17672e23316e2d8703e0c60a0e'
LOADER_DT='94f73e61aa75501919a0e04f7f2777a7a8f00f6a87e9a7b250f6cf25710810de'
OLD_RD='3ad0df6c6fa0a07cec6f34e3872043d6ccdfe0751a29a6e041e4353c05b01837'
OLD_CPIO='5158b1a0f489d4e2de77b69d87356ca3d5660ce3716d6fe33d14d5f63d049a7d'
NEW_INIT='0e06e0d1c5efc9b5c4c3656d4fa8b71234bb51adee01b6273e069cf125602b92'
EDITED=sorted('/images/'+k+'/'+p for k in ('fdt','ramdisk') for p in ('data','hash-1/value'))

def member(code,k):
    item, = [s for s in code.split(b'\0') if s.startswith(k+b'=')]
    return item.split(b'=',1)[1]

def switch_env(code, before, after, newargs, undo):
    # The default environment is a packed sequence of terminated strings.
    # Recover exactly 25 bytes from diagnostics inside the adjacent bootcmd,
    # keeping the whole table, its terminator and all other offsets fixed.
    args=member(code,b'bootargs')
    command=member(code,b'bootcmd')
    need(ARGS not in newargs[:-len(ARGS)] and newargs.endswith(ARGS),'opt-in token')
    plain=newargs[:-len(ARGS)]
    need(args==(newargs if undo else plain) and sha(plain+b'\0')==DT_ORIG,'bootargs')
    text=command
    for old,new in [(b'step=find_ok',b'find'),(b'step=read_ok',b'read'),(b'step=hash_ok',b'sha')]:
        left,right=(new,old) if undo else (old,new)
        need(text.count(b'echo '+left)==1,'boot stage')
        text=text.replace(b'echo '+left,b'echo '+right)
    def pack(a,c):
        return b'bootargs='+a+b'\0bootcmd='+c+b'\0'
    src=pack(args,command)
    dst=pack(plain if undo else newargs,text)
    tag=b'expected_fit_sha='+before.encode()+b'\0'
    need(code.count(src)==code.count(tag)==1 and len(src)==len(dst),'packed table')
    updated=code.replace(src,dst).replace(tag,b'expected_fit_sha='+after.encode()+b'\0')
    need(len(code)==len(updated) and updated.count(ARGS)==int(not undo),'environment')
    need(sha(updated if undo else code)==OLD_LOADER,'base loader')
    return updated

def board(tree,args,undo):
    fields=read_fdt(tree)
    key='/chosen/bootargs'
    old=bytes(fields[key])
    base=args[:-len(ARGS)]+b'\0'
    need(old==(args+b'\0' if undo else base),'tree bootargs')
    # Do not reserialize unrelated properties. The input DT has nonzero
    # inter-property padding which a normal writer would silently normalize.
    value=base if undo else args+b'\0'
    pos=span(tree,old)
    h=list(struct.unpack_from('>10I',tree))
    end=pos+len(old)+(-len(old)%4)
    need(h[2]+h[9]==h[3] and end<=h[3] and h[1]==len(tree) and not any(tree[pos+len(old):end]),'board framing')
    packed=value+bytes(-len(value)%4)
    delta=len(packed)-(end-pos)
    for index in (1,3,9):h[index]+=delta
    changed=struct.pack('>10I',*h)+tree[40:pos-8]+u32(len(value))+tree[pos-4:pos]+packed+tree[end:]
    now=read_fdt(changed)
    need(now.keys()==fields.keys() and [k for k in now if fields[k]!=now[k]]==[key],'tree delta')
    need(sha(changed if undo else tree)==BASE_BOARD,'base board')
    return changed

def ramdisk(data,init,undo):
    src=gzip.decompress(data)
    files=cpio(src)
    need(len(files)==162 and files['init'][2]==0o100755 and
         sha(files['init'][1])==(NEW_INIT if undo else INIT) and
         sha(init)==(INIT if undo else NEW_INIT),'init')
    need(sha(files['bin/busybox'][1])==BB and sha(files['bin/marble-window'][1])==APP,'tools')
    need(sum(k.endswith('.ko') for k in files)==19,'modules')
    if not undo:
        need(sha(src)==OLD_CPIO and sha(data)==OLD_RD,'prior ramdisk')
    out=bytearray()
    for k,(h,b,m) in files.items():
        if k=='TRAILER!!!':
            out.extend(h[:124])
            break
        if k=='init':
            b=init
            h=h[:54]+f'{len(b):08X}'.encode()+h[62:]
        out.extend(h);out.extend(b);out.extend(bytes(-len(b)%4))
    out.extend(bytes(-len(out)%512))
    del files,src
    if undo:need(sha(out)==OLD_CPIO,'restored newc')
    blob=gzip_slow(out)
    if undo:need(sha(blob)==OLD_RD,'restored gzip')
    return blob

def change_fit(src,path,newdt,rd):
    fields=read_fdt(src)
    replace=[]
    for label,body in [('fdt',newdt),('ramdisk',rd)]:
        for sub,repl in [('data',body),('hash-1/value',hashlib.sha256(body).digest())]:
            original=bytes(fields['/images/'+label+'/'+sub])
            at=span(src,original)
            replace.append((at-8,at+len(original)+(-len(original)%4),
                            u32(len(repl))+src[at-4:at]+repl+bytes(-len(repl)%4)))
    h=list(struct.unpack_from('>10I',src))
    end=h[3]+h[8]
    need(h[2]+h[9]==h[3] and h[1]==len(src)==33557032 and not any(src[end:]),'FIT shape')
    delta=sum(len(value)-(last-first) for first,last,value in replace)
    h[3]+=delta;h[9]+=delta
    spare=len(src)-end-delta
    need(spare>0,'FIT capacity')
    with path.open('xb') as f:
        f.write(struct.pack('>10I',*h))
        pos=40
        for first,last,value in sorted(replace):
            need(pos<=first and last<=end,'property span')
            f.write(memoryview(src)[pos:first]);f.write(value);pos=last
        f.write(memoryview(src)[pos:end]);f.write(bytes(spare))
    return spare

def inspect(code,fit,outer):
    capsule['layout'](code,fit,outer)
    need(len(outer)==34607104 and not any(outer[44:1580]) and not any(outer[OFF+len(fit):]),'android transport')
    fields=read_fdt(fit)
    need(bytes(fields['/configurations/default'])==b'marble\0','default')
    for k in ('kernel','fdt','ramdisk'):
        prefix='/images/'+k+'/'
        need(bytes(fields['/configurations/marble/'+k])==k.encode()+b'\0','config')
        need(hashlib.sha256(fields[prefix+'data']).digest()==bytes(fields[prefix+'hash-1/value']),k)
    need(sha(fields['/images/kernel/data'])==KERNEL,'kernel')
    tree=bytes(fields['/images/fdt/data'])
    need(bytes(read_fdt(tree)['/chosen/bootargs'])==member(code,b'bootargs')+b'\0','bootarg split')
    return tree, bytes(fields['/images/ramdisk/data'])

def transform(src,dest,pins,args,init,undo):
    with contextlib.ExitStack() as stack:
        fit=mapped(stack,src/FITFILE);outer=mapped(stack,src/BOOTFILE)
        need((sha(fit),sha(outer))==pins,'source pair')
        code,dt=capsule['decode'](outer)
        need(sha(dt)==LOADER_DT and '/chosen/bootargs' not in read_fdt(dt),'loader tree')
        tree,ram=inspect(code,fit,outer)
        freshdt=board(tree,args,undo)
        freshrd=ramdisk(ram,init,undo)
        del ram
        space=change_fit(fit,dest/FITFILE,freshdt,freshrd)
        result=mapped(stack,dest/FITFILE)
        new=sha(result)
        loader=switch_env(code,pins[0],new,args,undo)
        packed=gzip_slow(loader)+dt
        need(PAGE+len(packed)<OFF,'loader capacity')
        with (dest/BOOTFILE).open('xb') as f:
            f.write(outer[:8]+struct.pack('<I',len(packed))+outer[12:PAGE])
            f.write(packed);f.write(bytes(OFF-f.tell()))
            for pos in range(0,len(result),1048576):
                f.write(result[pos:pos+1048576]);time.sleep(.025)
            f.write(bytes(len(outer)-f.tell()))
        transport=mapped(stack,dest/BOOTFILE)
        need(capsule['decode'](transport)==(loader,dt),'header')
        need(inspect(loader,result,transport)==(freshdt,freshrd),'readback')
        a=read_fdt(fit);b=read_fdt(result)
        need(a.keys()==b.keys() and sorted(k for k in b if a[k]!=b[k])==EDITED,'FIT difference')
        del a,b
        for x,y in [(code,result),(loader,fit)]:
            try:capsule['layout'](x,y,transport)
            except ValueError as err:need(str(err)=='U-Boot digest','unexpected reason')
            else:raise ValueError('mixed pair accepted')
        return dict(boot=sha(transport),fit=new,boot_bytes=len(transport),fit_bytes=len(result),spare=space,
                    loader=sha(loader),board=sha(freshdt),init=sha(init),ramdisk=sha(freshrd),kernel=KERNEL,
                    changed_fit=EDITED,cmdline=sha(member(loader,b'bootargs')+b'\n'),blocks=8193,reads=9,
                    storage='boot_a',other_cpio_entries=160,early_modules=19,mismatches_refused=2,
                    policy_enabled=not undo,production_approved=False,device_boot=False,partition_io=False)

def build(d,name):
    w=work(d)
    need(re.fullmatch('pair[0-9]+',name) and not os.path.lexists(d/name),'fresh destination')
    need(sha(checked(d/'derived/init',NEW_INIT))==sha(render(d,payload(d))),'staged init')
    with tempfile.TemporaryDirectory(dir=d,prefix='.scratch-') as tmp:
        out=Path(tmp)/'new';out.mkdir()
        result=transform(w/'early-log-20261219/bundle1',out,(IMAGE,PAIR),cmdline(d),checked(d/'derived/init',NEW_INIT),False)
        (out/'report.json').write_text(json.dumps(result,sort_keys=True,indent=2)+'\n')
        need(not os.path.lexists(d/name),'destination collision')
        out.rename(d/name)
    return result
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==3,'DIR pairN')
    print(json.dumps(build(Path(sys.argv[1]).absolute(),sys.argv[2]),indent=2,sort_keys=True))
