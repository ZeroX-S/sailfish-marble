"""HVF QEMU only. Inject no host wake, sound, UI, USB or NIC."""
import hashlib,os,re,subprocess,sys,runpy,tempfile,gzip
from pathlib import Path
here=Path(__file__).resolve().parent
q=runpy.run_path(str(here.parent/'rebuild/qemu-smoke.py'))
ext=runpy.run_path(str(here.parent/'rebuild/early-modules.py'))
check=q['require'];sha=q['sha']
plugins={'earlier':'711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f',
         'reference':'c2caaea677a8a3fbcd7523d3d288662123c0fe224a46eca7aac620ee69b2438b',
         'protected':'1bf05419696b66316aceee85a2e087b0a1d8e50f7ad09e78d05397b0ac793237'}
def run(d,kind,tag):
    os.umask(0o077)
    delayed=kind.startswith('slow-')
    label=kind
    if delayed:
        kind=kind[5:]
    timing=kind=='timing-rpm'
    if timing:kind='rpm'
    if delayed:
        check(kind in plugins or kind=='rpm','delayed plugin control')
    check(re.fullmatch(r'[0-9]+',tag),'run number')
    check(kind=='rpm' or kind in plugins or kind in ('rtc','iphb','cancel','plain','auto','paired'),'test')
    log=d/(label+tag+'.log')
    check(not log.exists(),log)
    extra_plugin=[]
    if kind=='rpm':
        package='timing-rpm' if timing else 'rpm'
        update='b9981e4c9dbb290ed4ca84b2401a934a8187db4f662c4fc2e23f6cd0f21a298d' if timing else '2c6d8dad8ad4e763d4ae022444309c47efe3474982e3c74db13c1f811ffc9e69'
        for f,pin in {'updated.rpm':update,
                      'previous.rpm':'697abc43888bc0f4a28ee8e8ba288ede6fec96b4585d16b0b4aed758895f2fcb'}.items():
            data=(d/package/f).read_bytes()
            check(sha(data)==pin,f)
            extra_plugin.append((f,data,0o100400))
        usb=d.parent/'mtp-20261219/adaptation-marble-usb-modes-0.86.0+mer71-1.aarch64.rpm'
        check(sha(usb.read_bytes())=='a066b04efc3f77818d49fa13e9aa26aa1b228b419e16594ae4ef0603a17521ca','USB profile')
        extra_plugin.extend([('usb.rpm',usb.read_bytes(),0o100400),('transaction',(here/'transaction.sh').read_bytes(),0o100700)])
        kind='paired'
    if kind in plugins:
        data=(d/(kind+'.so')).read_bytes()
        check(sha(data)==plugins[kind],'plugin')
        extra_plugin=[('iphb.so',data,0o100644),('variant',kind.encode(),0o100444)]
        kind='paired'
    w=d.parent
    raw=ext['fit_inputs'](w/'audio-v9-lifecycle-20261217/paired-boot-development/paired-audio-fit.itb')[0]
    shell=next(b for n,h,b,m in ext['entries'](raw) if n=='bin/busybox')
    check(sha(shell)=='52151e7f322f926b64049cdaa1410dc3ea6485525e0624b05813791c219ae933','busybox')
    r=w/'kernel-power-20261219/release-tree/metadata/Image'
    check(sha(r.read_bytes())=='5a6c14eb70697d5e1483cdae6019ab031ef87d9ce1cf4637161006105478fde0','Image')
    items=[(n,b'',0o40755) for n in ('bin','dev','sys','proc','run','lower','root')]
    items.extend([('bin/busybox',shell,0o100755),('init',(here/'init').read_bytes(),0o100700),('mode',('iphb' if kind=='plain' else kind).encode(),0o100400)])
    items.extend(extra_plugin)
    extra=[]
    if kind in ('iphb','cancel','auto','paired'):
        mod=(d/'wfi.ko').read_bytes()
        check(sha(mod)=='923011740a7185ad589b0c7d35bcccad169b7829b373ac9204ab403b0e5435ba','QEMU WFI fixture')
        items.append(('wfi.ko',mod,0o100400))
    if kind in ('auto','paired'):
        auto=(d/'automatic').read_bytes()
        check(sha(auto)=='cf03b32f3907da4b2349294474377ef6c214b6754690a0a4b12a1b49f9be3769','MCE')
        items.append(('automatic',auto,0o100755))
    if delayed:
        late=(d/'delayed').read_bytes()
        check(sha(late)=='48c903a8592b5b5d77435b28976a7ade727eb8ebcbdc22f20fd5050617ab3bf1','test consumer')
        items.append(('delayed',late,0o100755))
    if kind!='rtc':
        root=w/'boot-candidate-20261219/revision2/lab8-qemu.ext4'
        with root.open('rb') as f:check(hashlib.file_digest(f,'sha256').hexdigest()=='f3bfcd2333303fbee6bf307d7f7bf67440d3105fe3ccc9834bf57c535dc590c3','root')
        items.extend([('listener',(d/'listener').read_bytes(),0o100755),('test',(here/'dsme.sh').read_bytes(),0o100755)])
        extra=['-drive',f'if=none,format=raw,readonly=on,id=lab,file={root}','-device','virtio-blk-pci,drive=lab,serial=marble-sleep-lab']
    with tempfile.TemporaryDirectory(dir=d) as t:
        rd=Path(t)/'rd';rd.write_bytes(gzip.compress(q['newc'](items),mtime=0))
        cmd=['qemu-system-aarch64','-machine','virt,accel=hvf','-cpu','host','-smp','2','-m','1536','-nodefaults',
             '-no-reboot','-display','none','-serial','stdio','-monitor','none','-nic','none','-kernel',str(r),'-initrd',str(rd),
             '-append','console=ttyAMA0 panic=-1 loglevel=7 no_console_suspend rdinit=/init rootfstype=ramfs marble_sleep_virt=1',*extra]
        with log.open('xb') as f:
            try:code=subprocess.run(cmd,stdin=subprocess.DEVNULL,stdout=f,stderr=subprocess.STDOUT,timeout=65 if label.endswith("rpm") else 42).returncode
            except subprocess.TimeoutExpired:f.write(b'\nguest_timeout=1\n');raise
    s=log.read_text(errors='replace')
    check(code==0 and s.splitlines().count('suspend_rc=0')==1 and 'reboot: Power down' in s,log)
    print('sleep_lab='+label+'|exit=0')
if __name__=='__main__':run(Path(sys.argv[1]).resolve(),*sys.argv[2:])
