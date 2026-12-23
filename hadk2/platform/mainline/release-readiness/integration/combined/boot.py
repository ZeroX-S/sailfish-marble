"""Boot the exact p4 initramfs and 796-package lab root. No hardware attachment."""
from pathlib import Path
import json,hashlib,runpy,gzip,re,sys,tempfile,os
here=Path(__file__).resolve().parent
res=here.parents[1]/'kernel/rescue'
usb=runpy.run_path(str(res/'test-usb.py'))
pins=runpy.run_path(str(res/'verify.py'))['pins']
virt=usb['virt'];check=usb['check'];sha=usb['sha']
def digest(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def valid(s):
    for tag in ('guest_kernel=7.2.8-marble-hadk2','guest_assert_rc=0',
                'handoff=pass|vg=sailfish|lv=root|sda33=userdata|pid1=systemd|sfos=5.3.0.26',
                'integrated_qemu=verified|packages=796|kernel_modules=1393|mce_pm=available|suspend_requested=0',
                'release_pair=verified|kernel=hadk2|dsme=1.hadk2.4|usb=mer71-1|activated=0',
                "qemu_memory=('normal',)|fd_count=2",
                '/usr/lib64/dsme/marble-iphb.so: OK','/usr/lib64/dsme/iphb.so: OK',
                '/usr/libexec/marble-usb/usb_moded: OK','/usr/sbin/usb_moded: OK','/etc/dsme/modules.conf: OK',
                '/usr/lib64/libhybris-platformcommon.so.1.0.0: OK'):
        check(s.splitlines().count(tag)==1,tag)
    check(re.search(r'^mounted_root=dm-\d+\|name=sailfish-root\|pv=sda33\|dev=\d+:\d+$',s,re.M),'root source')
    for text in ('rescue-enter','Kernel panic','dummy_udc','dummy_hcd','WARNING: CPU:','BUG: ','Oops: ','Failed to start','No such file'):
        check(text not in s,text)
def run(d,tag):
    os.umask(0o077)
    check(re.fullmatch(r'boot[0-9]+',tag),'tag')
    out=d/tag;out.mkdir()
    base=d.parent/'usb-lab-20261219-rollback/p4'
    raw=(base/'offline-only.fit.bin').read_bytes()
    check(sha(raw)==pins['p4'][1] and digest(base/'offline-only.boot.bin')==pins['p4'][0],'transport pin')
    kernel,_=usb['unpack'](base/'offline-only.fit.bin',pins['p4'][1])
    rd=bytes(usb['ref']['properties'](raw)['/images/ramdisk/data'])
    source=d/'lab10-qemu.ext4'
    check(source.is_file() and not source.is_symlink() and source.stat().st_size==2304*1024**2,'source')
    h=digest(source)
    check((d/'export.log').read_text().splitlines()[-1]==h+'  lab10-qemu.ext4','export digest')
    with tempfile.TemporaryDirectory(dir=out) as path:
        disk=Path(path)/'lab.raw'
        virt['gpt'](disk,'userdata')
        append=virt['newc']([('lab-create',virt['fixture'],0o100700)])
        virt['run'](disk,rd+bytes(-len(rd)%4)+gzip.compress(append,mtime=0),kernel,out/'setup.log',
                    'fixture_created=pass',source=source,limit=180)
        for n in range(2):
            log=out/f'boot{n}.log'
            s=virt['run'](disk,rd,kernel,log,'guest_assert_rc=0',limit=80)
            valid(s)
            print('normal='+str(n)+'|packages=796|explicit_boot=1|desktop=0|physical=0',flush=True)
    r=dict(kernel=sha(kernel),initramfs=sha(rd),fit=sha(raw),root=h,boots=2,
           inventory=796,modules=1393,physical=False,hardware_service_activation=False)
    (out/'boot.json').write_text(json.dumps(r,sort_keys=True,indent=2)+'\n')
if __name__=='__main__':run(Path(sys.argv[1]).resolve(),sys.argv[2])
