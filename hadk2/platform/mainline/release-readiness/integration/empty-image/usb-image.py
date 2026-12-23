"""Generate or reverse a private RAM second stage. No USB API or UFS loader."""
from storage import *
from engine import NEW_INIT, FITFILE, KERNEL, IMAGE
from transport import (NEW_FIT, FIRST, PREVIOUS, SIZE, OUT, mapped, read_layout, v4_header, origin,
                       read_fdt, cpio, gzip_slow, gzip, contextlib, struct)
from bundle import rewrite_fit
ORIGINAL_USB='b61277bbd0c535e6ca91a0fee4bf7b705fcd7afb22fc43e94326de8a9ea4dd6a'
ORIGINAL_RD='e57265574c213223ea826a91b5c4c29d3530dbec65de6b4ff50815e78f28668d'

def rd_update(src,after,prev):
    entries=cpio(gzip.decompress(src))
    need(len(entries)==162 and entries['init'][2]==0o100755 and sha(entries['init'][1])==prev,'current init')
    output=bytearray()
    for k,(h,b,m) in entries.items():
        if k=='TRAILER!!!':
            output.extend(h[:124]);break
        if k=='init':
            b=after
            h=h[:54]+f'{len(b):08X}'.encode()+h[62:]
        output.extend(h);output.extend(b);output.extend(bytes(-len(b)%4))
    output.extend(bytes(-len(output)%512))
    result=cpio(output)
    need(entries.keys()==result.keys() and sum(n.endswith('.ko') for n in result)==19,'ramdisk index')
    need([k for k in result if result[k]!=entries[k] and k!='TRAILER!!!']==['init'],'ramdisk delta')
    need(result['init'][1]==after and result['init'][0][:54]==entries['init'][0][:54] and
         result['init'][0][62:]==entries['init'][0][62:],'init bytes')
    del entries,result
    return gzip_slow(output)

def image(source,wrap,target,expected,current,updated,init):
    with contextlib.ExitStack() as stack:
        fit=mapped(stack,source)
        usb=mapped(stack,wrap)
        need((sha(fit),sha(usb))==expected,'expected RAM stage')
        info,layout=read_layout(usb,fit,expected[0])
        before=read_fdt(fit)
        content=bytes(before['/images/ramdisk/data'])
        del before
        need(sha(content)==current,'source initrd')
        fresh=rd_update(content,init,updated)
        del content
        free=rewrite_fit(fit,target/FITFILE,fresh,expected_init=current)
        changed=mapped(stack,target/FITFILE)
        a=read_fdt(fit);b=read_fdt(changed)
        need(sorted(k for k,v in b.items() if a.get(k)!=v)==['/images/ramdisk/data','/images/ramdisk/hash-1/value'] and a.keys()==b.keys(),'FIT scope')
        need(sha(b['/images/kernel/data'])==KERNEL and b['/images/ramdisk/data']==fresh,'unchanged kernel')
        del a,b
        need(len(changed)==len(fit)==33557032 and len(usb)==SIZE,'stage size')
        with (target/OUT).open('xb') as output:
            output.write(v4_header(len(changed)))
            for pos in range(0,len(changed),1048576):
                output.write(changed[pos:pos+1048576]);time.sleep(.025)
            output.write(bytes(SIZE-output.tell()))
        rendered=mapped(stack,target/OUT)
        actual,protected=read_layout(rendered,changed,sha(changed))
        need(protected==layout and actual['bootarg_sha']==info['bootarg_sha'] and
             actual['arm64_image_span']==info['arm64_image_span'],'board or arguments changed')
        need(sha(rendered)!=sha(usb) and sha(rendered)!=PREVIOUS and sha(changed)!=IMAGE,'distinct image')
        return dict(transport=actual,remaining_fit_padding=free,ramdisk=sha(fresh),init=sha(init),
            changed_ramdisk_entries=['init'],original_entries=160,early_modules=19,
            first_stage=FIRST,root='volatile',physical_access=False,booted=False,release=False)

def build(d,label):
    t=directory(d)
    need(re.fullmatch(r'usb[0-9]+',label) and not os.path.lexists(d/label),'private output name')
    origin(t)
    inputs,meta=derived(d)
    init=checked(d/'storage/storage-init',meta['updated'])
    need(init==inputs['storage-init'],'init input')
    with tempfile.TemporaryDirectory(prefix='.usb-',dir=d) as tmp:
        out=Path(tmp)/'out';out.mkdir()
        record=image(t/'pair1'/FITFILE,t/OUT,out,(NEW_FIT,ORIGINAL_USB),ORIGINAL_RD,NEW_INIT,init)
        (out/'record.json').write_text(json.dumps(record,sort_keys=True,indent=2)+'\n')
        out.rename(d/label)
    return record

def reverse(d):
    t=directory(d)
    first=d/'usb1';second=d/'usb2'
    record=json.loads((first/'record.json').read_text())
    need(record==json.loads((second/'record.json').read_text()),'repeat build')
    expected=(record['transport']['fit_sha'],record['transport']['transport_sha'])
    need(record['init']==sha((d/'storage/storage-init').read_bytes()) and expected[1]!=ORIGINAL_USB,'reported trial')
    def identical(a,b):
        with a.open('rb') as x,b.open('rb') as y:
            while True:
                z=x.read(1048576);need(z==y.read(1048576),'comparison')
                if not z:break
                time.sleep(.025)
    for label in [FITFILE,OUT]:identical(first/label,second/label)
    with tempfile.TemporaryDirectory(prefix='.undo-',dir=d) as tmp:
        root=Path(tmp)
        back=image(first/FITFILE,first/OUT,root,expected,record['ramdisk'],record['init'],checked(t/'derived/init',NEW_INIT))
        need((back['transport']['fit_sha'],back['transport']['transport_sha'])==(NEW_FIT,ORIGINAL_USB) and
             back['ramdisk']==ORIGINAL_RD,'rollback')
        identical(root/OUT,t/OUT)
        identical(root/FITFILE,t/'pair1'/FITFILE)
    need(not root.exists(),'scratch')
    return dict(verified=record,restored=back,builds=2,byte_match=True,usb_started=False,
                system_rollback=False,device_partition_changes=False,temporary_files_removed=True)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).absolute()
    if sys.argv[1]=='--reverse' and len(sys.argv)==3:result=reverse(d)
    else:
        need(sys.argv[1]=='--derive' and len(sys.argv)==4,'--derive DIR usbN or --reverse DIR')
        result=build(d,sys.argv[3])
    print(json.dumps(result,indent=2,sort_keys=True))
