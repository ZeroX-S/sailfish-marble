"""Verify both USB images and the return path without replaying the build."""
import stat
from storage import *
from transport import (NEW_FIT, FIRST, PREVIOUS, SIZE, OUT, mapped, read_layout, v4_header, origin,
                       read_fdt, cpio, gzip, contextlib, struct)
from engine import FITFILE,KERNEL
from bundle import BB,APP
def payload_digest(archive):
    e=cpio(gzip.decompress(archive))
    need(len(e)==162 and sha(e['bin/busybox'][1])==BB and sha(e['bin/marble-window'][1])==APP,'tool identity')
    need(e['init'][2]==0o100755,'init mode')
    return {k:(sha(h),sha(b),m) for k,(h,b,m) in e.items() if k not in ('init','TRAILER!!!')},e['init'][1]
def readback(d):
    prev=directory(d)
    revised,meta=derived(d)
    need(json.loads((d/'storage.json').read_text())==meta,'profile')
    origin(prev)
    record=json.loads((d/'reverse.json').read_text())
    need(record['byte_match'] and record['builds']==2 and record['temporary_files_removed'] and not record['usb_started'],'reconstruction')
    with contextlib.ExitStack() as st:
        def load(p):
            need(p.is_file() and not p.is_symlink() and stat.S_IMODE(p.stat().st_mode)==0o600,'permissions')
            return mapped(st,p)
        oldfit=load(prev/'pair1'/FITFILE)
        oldusb=load(prev/OUT)
        info,reference=read_layout(oldusb,oldfit,NEW_FIT)
        need(record['restored']['transport']==info,'reference image')
        originals,old_init=payload_digest(read_fdt(oldfit)['/images/ramdisk/data'])
        need(len(originals)==160 and sha(old_init)==NEW_INIT,'base contents')
        t=record['verified']['transport']
        need(t['fit_sha']!=NEW_FIT and t['transport_sha'] not in [PREVIOUS,info['transport_sha']],'role')
        for label in ('usb1','usb2'):
            f=load(d/label/FITFILE);usb=load(d/label/OUT)
            actual,protected=read_layout(usb,f,t['fit_sha'])
            need(actual==t and reference==protected and len(usb)==SIZE,'USB readback')
            need(json.loads((d/label/'record.json').read_text())==record['verified'],'reports')
            parts=read_fdt(f)
            need(sha(parts['/images/kernel/data'])==KERNEL and
                 sha(parts['/images/ramdisk/data'])==record['verified']['ramdisk'],'kernel or ramdisk')
            other,init=payload_digest(parts['/images/ramdisk/data'])
            need(other==originals and init==revised['storage-init'] and init.count(revised['publish'])==1,'initramfs drift')
            need(init.count(revised['storage'])==1 and init.count(b'trial_volumes || rescue')==2,'storage rules')
            del parts
    return dict(first=FIRST,bytes=SIZE,trial_fit=t['fit_sha'],trial_usb=t['transport_sha'],
        prior_usb=info['transport_sha'],init=meta['updated'],early_modules=sum(k.endswith('.ko') for k in originals),
        retained=160,readbacks=2,exact_rollback=True,device_trial=False,signed=False,production_ready=False)
if __name__=='__main__':print(json.dumps(readback(Path(sys.argv[1]).absolute()),indent=2,sort_keys=True))
