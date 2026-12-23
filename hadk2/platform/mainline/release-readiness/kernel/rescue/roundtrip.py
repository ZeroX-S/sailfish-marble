#!/usr/bin/env python3
"""Exercise two real SFOS roots, a synthetic home and early rescue on one disposable virtual disk."""
import gzip,hashlib,os,re,json,runpy,sys,tempfile,stat,subprocess,shutil
from pathlib import Path
here=Path(__file__).resolve().parent
usb=runpy.run_path(str(here/'test-usb.py'))
virt=usb['virt']
checks=runpy.run_path(str(here/'verify.py'))
check=usb['check'];sha=usb['sha'];exact=checks['exact'];digest=checks['digest']
fit_sha='375653947765819056739d28cefb3f35252ce797278bc9b28fd2a184ba7396ee'
old='bfeb1cd52d97d8103e8af9b5f153f704d0098bb9661d1b1036a139e18d8fbea8'
base='f3bfcd2333303fbee6bf307d7f7bf67440d3105fe3ccc9834bf57c535dc590c3'
new='17d046a1baed527f818ea6fc056bc14f9ac107b8cb162d2de6b6135352940526'
def labfile(name,blob):
    return (name,blob,stat.S_IFREG|0o700)
def text(name,value):
    return labfile('lab/'+name,(value+'\n').encode())
def append(rd,items):
    return rd+bytes(-len(rd)%4)+gzip.compress(virt['newc'](items),mtime=0)
def boot_system(disk,log,kernel,rd,upgraded):
    s=virt['run'](disk,rd,kernel,log,'guest_assert_rc=0',limit=90)
    for msg in ('guest_kernel=7.2.8-marble-hadk2','handoff=pass|vg=sailfish|lv=root|sda33=userdata|pid1=systemd|sfos=5.3.0.26',
                'guest_assert_rc=0','integrated_qemu=verified|packages=795|kernel_modules=1393|mce_pm=available|suspend_requested=0'):
        exact(s,msg)
    check(("qemu_memory=('normal',)|fd_count=2" in s)==upgraded,'root identity')
    if upgraded:check(re.search(r'^mounted_root=dm-[1-9]\d*\|name=sailfish-root\|pv=sda33\|dev=\d+:\d+$',s,re.M),'upgraded root')
    check('rescue-enter' not in s and 'dummy_hcd' not in s,'normal path')
def run(d,label):
    check(re.fullmatch(r'[a-z0-9-]+',label),'output name')
    q=d.parent/'boot-candidate-20261219'
    roots={old:q/'lab6-qemu.ext4',new:d/'lab8-mapped.ext4'}
    for h,source in roots.items():
        check(source.is_file() and not source.is_symlink() and source.stat().st_size==2304*1024**2 and digest(source)==h,'source root')
    fit=d/'p4/offline-only.fit.bin'
    kernel,raw=usb['unpack'](fit,fit_sha)
    rd=bytes(usb['ref']['properties'](fit.read_bytes())['/images/ramdisk/data'])
    check(sha(rd)=='27a2cdfa4bba27f693a54c9dce4c2107124025f9008e449f5173f28785641502','initramfs')
    check(shutil.disk_usage(d).free>9*1024**3,'insufficient temporary space')
    out=d/label;out.mkdir(mode=0o700)
    home=''
    with tempfile.TemporaryDirectory(dir=out) as t:
        disk=Path(t)/'fixture.raw'
        virt['gpt'](disk,'userdata',2*virt['size'])
        for step in ('install','prior','stage','gap','recover-gap','after-gap','switch','upgraded','damage','recover-damage','audit','returned'):
            log=out/(step+'.log')
            check(disk.is_file() and not disk.is_symlink() and disk.stat().st_nlink==1 and disk.stat().st_size==6*1024**3,'scratch file')
            if step in ('prior','after-gap','upgraded','returned'):
                boot_system(disk,log,kernel,rd,step=='upgraded')
            elif step.startswith('recover-'):
                recover(d,disk,step[8:],home,log,kernel,raw)
            else:
                h=new if step in ('stage','damage') else old
                items=[('lab',b'',stat.S_IFDIR|0o700),labfile('lab-create',(here/'stage-lab.sh').read_bytes()),
                       labfile('lab/disk-check',(here/'disk-check.sh').read_bytes()),text('step',step),
                       text('expected',h),text('home-sha',home)]
                s=virt['run'](disk,append(rd,items),kernel,log,'completed='+step,source=roots[h],limit=230)
                if step=='install':
                    home=re.search(r'^home_verified=([a-f0-9]{64})$',s,re.M)[1]
                exact(s,'home_verified='+home)
                if step in ('install','stage'):exact(s,'copy_verified='+h)
                if step=='audit':exact(s,'rollback_root='+old)
            print('step='+step+'|status=pass',flush=True)
    print('roundtrip=pass|physical=0|phases=12|home='+home,flush=True)

def recover(d,disk,mode,home,log,kernel,raw):
    check(mode in ('gap','damage') and re.fullmatch('[0-9a-f]{64}',home),'recovery state')
    reason='root-lv-missing' if mode=='gap' else 'root-abi-digest'
    # All host/test content is confined to a second, non-shipping CPIO.
    rd=usb['fixture'](d,raw,mode,trace='clean-fix')
    cmd=b"""
client -T root@192.168.231.1 '/bin/busybox sh /lab/undo' </dev/null >/run/undo-output || {
 bb cat /run/undo-output
 exit 80
}
bb cat /run/undo-output
echo 'authenticated_rollback=pass'
"""
    watch=(here/'watch.sh').read_bytes()
    check(watch.count(b'1 16 /lab/link-namespace')==1,'guest timeout')
    rd=append(rd,[labfile('lab/host',(here/'host.sh').read_bytes()+cmd),
                  labfile('lab/watch',watch.replace(b'1 16 /lab/link-namespace',b'2 175 /lab/link-namespace')),
                  text('home-sha',home),labfile('lab/disk-check',(here/'disk-check.sh').read_bytes()),
                  labfile('lab/undo',(here/'undo-lab.sh').read_bytes())])
    check(disk.parent.parent==log.parent and disk.name=='fixture.raw' and not disk.is_symlink() and disk.is_file(),'test disk')
    image=disk.parent/'kernel';ram=disk.parent/'ram'
    image.write_bytes(kernel);ram.write_bytes(rd)
    argv=['qemu-system-aarch64','-machine','virt,accel=hvf','-cpu','host','-smp','2','-m','1536','-nodefaults',
          '-no-reboot','-display','none','-serial','stdio','-monitor','none','-nic','none','-kernel',str(image),
          '-initrd',str(ram),'-append','console=ttyAMA0 panic=-1 loglevel=6 rdinit=/lab/lab-start rootfstype=ramfs marble_rescue_lab=1',
          '-device','virtio-scsi-pci,id=lab','-drive',f'file={disk},if=none,id=fixture,format=raw',
          '-device','scsi-hd,drive=fixture,bus=lab.0,serial=MARBLEVIRT01,logical_block_size=4096,physical_block_size=4096']
    r=subprocess.run(argv,capture_output=True,text=True,stdin=subprocess.DEVNULL,timeout=210)
    data='\n'.join(l for l in (r.stdout+r.stderr).splitlines() if 'ssh-ed25519 ' not in l and 'Fingerprint:' not in l)+'\n'
    data=re.sub(r'(?i)serialnumber: .*','serialnumber: <omitted>',data)
    log.write_text(data)
    check(r.returncode==0 and 'Kernel panic' not in data and 'block protection failed' not in data and 'handoff=pass' not in data,log)
    for marker in ('reason='+reason,'host_module='+usb['host_modules']['clean-fix'],'authenticated_rollback=pass',
                   'controlled_host=pass','rescue_pty=pass','rescue_lab_rc=0','validated_previous='+old,
                   'rollback_preflight='+mode+'|protected=4','home_verified='+home,'rollback_committed='+mode+'|root=restored|pv=ro'):
        exact(data,marker)
if __name__=='__main__':
    os.umask(0o077)
    run(Path(sys.argv[1]).resolve(),sys.argv[2])
