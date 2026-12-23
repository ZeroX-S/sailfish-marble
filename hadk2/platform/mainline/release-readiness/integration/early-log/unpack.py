#!/usr/bin/env python3
"""Validate both archived variants without booting them or extracting user files."""
from stage import *
from bundle import mapped,verify_cpio,compare,NEW
import contextlib,struct
PAIR='c3b07b75175237337083c6af374f4d06f4e4a169a166048134cf4d26c5863fda'
IMAGE='d9df7bdfbc99bc46d717ea374985c4805862ffa3833ac5f2d64eb7b24df554ce'
def validate(d):
    result=[]
    for name in ('bundle1','bundle2'):
        b=d/name
        report=json.loads((b/'report.json').read_text())
        need(report==json.loads((d/(name+'.json')).read_text()),'report')
        with contextlib.ExitStack() as stack:
            old_fit=mapped(stack,directory(d)/'offline-only.fit.bin')
            old_boot=mapped(stack,directory(d)/'offline-only.boot.bin')
            new_fit=mapped(stack,b/'offline-only.fit.bin')
            new_boot=mapped(stack,b/'offline-only.boot.bin')
            need(sha(old_fit)==FIT and sha(old_boot)==BOOT,'base')
            need(sha(new_fit)==report['fit']==IMAGE and sha(new_boot)==report['boot']==PAIR,'paired result')
            need(len(new_boot)==len(old_boot)==report['boot_bytes'] and len(new_fit)==report['fit_bytes'],'dimensions')
            loader,dt=capsule['decode'](new_boot)
            old,old_dt=capsule['decode'](old_boot)
            need(new_boot[:8]==old_boot[:8] and new_boot[12:PAGE]==old_boot[12:PAGE],'unchanged v4 header')
            need(memoryview(new_boot)[OFF:OFF+len(new_fit)]==memoryview(new_fit) and not any(new_boot[OFF+len(new_fit):]),'embedded FIT')
            need(loader.count(b'expected_fit_sha='+IMAGE.encode()+b'\0')==1,'retained loader token')
            need(old_dt==dt and loader.replace(IMAGE.encode(),FIT.encode())==old,'unchanged loader')
            capsule['layout'](loader,new_fit,new_boot)
            for code,fit in [(loader,old_fit),(old,new_fit)]:
                try:capsule['layout'](code,fit,new_boot)
                except ValueError as ex:need(str(ex)=='U-Boot digest','mismatch')
                else:raise ValueError('mismatched boot pair accepted')
            need(compare(old_fit,new_fit)==report['changed_properties'],'FIT delta')
            fdt=read_fdt(new_fit)
            gz=bytes(fdt['/images/ramdisk/data'])
            need(sha(gz)==report['ramdisk_gzip'] and len(gz)==report['ramdisk_bytes'],'cpio size')
            del fdt
            h=struct.unpack_from('>10I',new_fit)
            need(len(new_fit)-h[3]-h[8]==report['remaining_padding']==275812 and not any(new_fit[h[3]+h[8]:]),'padding')
            need(report['kernel_gzip']==KERNEL and report['dt']==FDT and report['reader']==APP,'component pins')
            need(report['bootargs_changed']==report['flashed']==report['device_booted']==False,'scope')
        result.append(report)
    need(result[0]==result[1],'repeat result')
    original_archive=original(d);raw=gzip.decompress(gz)
    verify_cpio(original_archive,raw,d)
    records=table(raw)
    need(records[NEW][1]==(d/'staged/reader').read_bytes(),'reader')
    need(records['bin/busybox'][1]==(d/'staged/busybox').read_bytes(),'initrd BusyBox')
    code=records['init'][1]
    need(code==(d/'staged/init.preview').read_bytes() and sha(code)==report['init'],'init')
    for key in ['hooks','charge']:
        part=(d/'staged'/key).read_bytes().split(b'\n',1)[1]
        need(code.count(part)==1,key)
    need(code.count((d/'staged/unit').read_bytes())==1,'unit body')
    need(len(records)==162 and report['original_other_files']==159,'scope')
    return dict(boot=PAIR,fit=IMAGE,dt=FDT,kernel_gzip=KERNEL,remaining_padding=report['remaining_padding'],copies=2,reader=APP,init=report['init'],
        retained_entries=159,changed_entries=['init'],added_entries=[NEW],early_modules=19,recovery_unchanged=True,
        mixed_loader_cases=4,hardware_boot=False,phone_install=False)
if __name__=='__main__':print(json.dumps(validate(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
