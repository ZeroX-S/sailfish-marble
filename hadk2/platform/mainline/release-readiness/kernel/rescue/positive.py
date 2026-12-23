#!/usr/bin/env python3
"""Verify the actual re-packed initramfs (no harness files) to SFOS PID 1."""
from pathlib import Path
import gzip,runpy,sys,json,os,tempfile,hashlib
here=Path(__file__).resolve().parent
usb=runpy.run_path(str(here/'test-usb.py'))
virt=usb['virt'];sha=usb['sha'];check=usb['check']
def verify(d,version,run):
    out=d/run;out.mkdir(mode=0o700)
    meta=json.loads((d/version/'report.json').read_text())
    base=d.parent/'boot-candidate-20261219/revision2'
    fit=(d/version/'offline-only.fit.bin').read_bytes()
    check(sha(fit)==meta['fit'],'input')
    props=usb['ref']['properties'](fit)
    image=gzip.decompress(props['/images/kernel/data']);initrd=bytes(props['/images/ramdisk/data'])
    check(sha(image)==virt['builder']['IMAGE'] and sha(initrd)==meta['initramfs'],'paired')
    source=base/'lab8-qemu.ext4'
    expected='f3bfcd2333303fbee6bf307d7f7bf67440d3105fe3ccc9834bf57c535dc590c3'
    with source.open('rb') as f:check(hashlib.file_digest(f,'sha256').hexdigest()==expected,'root file')
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        disk=Path(tmp)/'lab.raw'
        virt['gpt'](disk,'userdata')
        append=virt['newc']([('lab-create',virt['fixture'],0o100700)])
        virt['run'](disk,initrd+bytes(-len(initrd)%4)+gzip.compress(append,mtime=0),
                    image,out/'setup.log','fixture_created=pass',source=source,limit=160)
        for i in range(2):
            data=virt['run'](disk,initrd,image,out/f'normal{i}.log','guest_assert_rc=0',limit=40)
            for expected_text in ('guest_kernel='+meta['version'],'handoff=pass|vg=sailfish|lv=root|sda33=userdata|pid1=systemd|sfos=5.3.0.26',
                              "qemu_memory=('normal',)|fd_count=2",
                              'integrated_qemu=verified|packages=795|kernel_modules=1393|mce_pm=available|suspend_requested=0'):
                check(data.count(expected_text)==1,expected_text)
            check('rescue-enter' not in data and 'dummy_hcd' not in data,'normal path')
            print(f'normal={i}|packages=795|psi=2|guest_init_unchanged=1|physical_boot=0')
    (out/'report.json').write_text(json.dumps(dict(fit=meta['fit'],ramdisk=meta['initramfs'],fs=expected,
        handoffs=2,root_packages=795,test_target=True,desktop=False,physical=False),indent=2)+'\n')
if __name__=='__main__':
    os.umask(0o077)
    verify(Path(sys.argv[1]).resolve(),sys.argv[2],sys.argv[3])
