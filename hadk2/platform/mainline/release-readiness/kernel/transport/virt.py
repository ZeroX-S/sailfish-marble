#!/usr/bin/env python3
"""Only creates regular files inside a fresh temp dir. No host/phone block
device, serial port, USB or network is passed to the QEMU guest."""
import gzip,hashlib,struct,runpy,tempfile,os,json,sys,uuid,zlib,stat,time,subprocess
from pathlib import Path
here=Path(__file__).resolve().parent
builder=runpy.run_path(str(here/'capsule.py'))
newc=runpy.run_path(str(here.parent/'rebuild/qemu-smoke.py'))['newc']
check=builder['require'];sha=builder['sha']
size=3*1024**3
sector=4096
serial='MARBLEVIRT01'
def gpt(path,label,capacity=size):
    """Only one Linux LVM partition, slot 33. Synthetic non-handset geometry."""
    check(capacity in (size,2*size),'synthetic disk size')
    total=capacity//sector
    linux=uuid.UUID('e6d6d379-f507-44c2-a23c-238f2a3df928').bytes_le
    table=bytearray(128*128)
    struct.pack_into('<16s16sQQQ72s',table,32*128,linux,uuid.UUID(int=3).bytes_le,
                     256,total-257,0,label.encode('utf-16le'))
    with path.open('xb') as f:
        f.truncate(capacity)
        f.seek(446)
        f.write(struct.pack('<B3sB3sII',0,b'\0\x02\0',0xee,b'\xff'*3,1,total-1))
        f.seek(510);f.write(b'\x55\xaa')
        for start,backup,loc in [(1,total-1,2),(total-1,1,total-5)]:
            h=bytearray(struct.pack('<8sIIIIQQQQ16sQIII',b'EFI PART',65536,92,0,0,
                    start,backup,6,total-6,uuid.UUID(int=2).bytes_le,loc,128,128,zlib.crc32(table)))
            struct.pack_into('<I',h,16,zlib.crc32(h))
            f.seek(sector*start);f.write(h)
            f.seek(sector*loc);f.write(table)
def run(disk,rd,kernel,log,expect,source=None,limit=100):
    with tempfile.TemporaryDirectory() as d:
        d=Path(d);(d/'Image').write_bytes(kernel);(d/'initrd').write_bytes(rd)
        cmdline='console=ttyAMA0 earlycon=pl011,mmio,0x09000000 loglevel=5 panic=-1 rootfstype=ramfs marble_offline=1 '
        cmdline+=('rdinit=/lab-create' if source else 'rdinit=/init systemd.unit=marble-lab.target systemd.unified_cgroup_hierarchy=1 systemd.log_target=console systemd.show_status=yes')
        devices=['-device','virtio-scsi-pci,id=scsi0','-drive',f'file={disk},if=none,id=testdisk,format=raw'+('' if source else ',snapshot=on'),
            '-device',f'scsi-hd,drive=testdisk,bus=scsi0.0,logical_block_size=4096,physical_block_size=4096,serial={serial}']
        if source:devices+=['-drive',f'if=none,id=fsdata,file={source},readonly=on,format=raw','-device','virtio-blk-pci,drive=fsdata']
        args=['qemu-system-aarch64','-machine','virt,accel=hvf','-cpu','host','-m','2048','-smp','2','-display','none',
              '-nodefaults','-no-reboot','-monitor','none','-nic','none','-serial','stdio','-kernel',str(d/'Image'),
              '-initrd',str(d/'initrd'),'-append',cmdline,*devices]
        with log.open('wb') as stream:
            p=subprocess.Popen(args,stdout=stream,stderr=subprocess.STDOUT,stdin=subprocess.DEVNULL)
            try:
                until=time.monotonic()+limit
                while p.poll() is None and time.monotonic()<until:
                    s=log.read_bytes()
                    if (not source and (expect.encode() in s or b'guest_assert_rc=' in s or b'marble-lvm2: ' in s)) or b'Kernel panic' in s:break
                    time.sleep(.2)
            finally:
                if p.poll() is None:
                    p.terminate()
                    try:p.wait(5)
                    except subprocess.TimeoutExpired:p.kill();p.wait()
        s=log.read_text(errors='replace')
        check(expect in s and all(x not in s for x in ('BUG: ','Kernel panic','Oops: ','WARNING: CPU:','Unknown symbol')),log)
        if source:check(p.returncode==0 and 'fixture_result=0' in s,log)
        return s
# The writing phase uses only synthetic disposable GPT bytes made above.
fixture=b'''#!/bin/busybox sh
set -eu
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
bb(){ /bin/busybox "$@"; }
finish(){
 rc=$?
 trap - EXIT
 echo "fixture_result=$rc"
 bb sync
 bb poweroff -f
}
trap finish EXIT
bb mount -t devtmpfs devtmpfs /dev
bb mount -t proc proc /proc
bb mount -t sysfs sysfs /sys
bb mount -t tmpfs tmpfs /run
[ "$(bb tr -d '\\000' < /proc/device-tree/compatible)" = linux,dummy-virt ]
bb grep -qw 'marble_offline=1' /proc/cmdline
for n in 1 2 3 4 5;do
 [ -b /dev/sda33 ] && [ -b /dev/vda ] && break
 bb sleep 1
done
bb cat /proc/partitions
[ -b /dev/sda33 ] && [ -b /dev/vda ] || exit 10
[ "$(bb cat /sys/block/sda/size)" = 6291456 ]
[ "$(bb cat /sys/block/vda/size)" = 4718592 ]
[ "$(bb cat /sys/block/vda/ro)" = 1 ]
[ "$(bb cat /sys/block/sda/queue/logical_block_size)" = 4096 ]
bb grep -Fxq PARTNAME=userdata /sys/class/block/sda33/uevent
bb grep -q MARBLEVIRT01 /sys/block/sda/device/vpd_pg80
/bin/lvm pvcreate --devices /dev/sda33 /dev/sda33
/bin/lvm vgcreate --devices /dev/sda33 sailfish /dev/sda33
/bin/lvm lvcreate --devices /dev/sda33 -L 2304M -n root sailfish
/bin/lvm vgmknodes --devices /dev/sda33 sailfish
[ "$(bb cat /sys/block/dm-0/dm/name)" = sailfish-root ]
bb dd if=/dev/vda of=/dev/mapper/sailfish-root bs=1M count=2304
bb sync
/bin/lvm vgchange -an --devices /dev/sda33 sailfish
echo fixture_created=pass
'''
def main(base,tag):
    os.umask(0o077)
    out=base/tag;out.mkdir()
    info=json.loads((base/'candidate/report.json').read_text())
    fit=(base/'candidate/offline-only.fit.bin').read_bytes()
    check(sha(fit)==info['fit']=='a3331646c4b2bbe3554dbeed1ac93c1d0bffa8a70576ae17ab9cabd4ed94ede6','FIT')
    props=builder['pair']['properties'](fit)
    kernel=gzip.decompress(props['/images/kernel/data'])
    rd=bytes(props['/images/ramdisk/data'])
    check(sha(kernel)==info['kernel_sha256'] and sha(rd)==info['initramfs'],'payloads')
    power_test=(base/'expect-psi').is_file()
    with tempfile.TemporaryDirectory(dir=out) as td:
        tmp=Path(td)
        gpt(tmp/'reject.raw','not_userdata')
        err=run(tmp/'reject.raw',rd,kernel,out/'guard.log','marble-lvm2: userdata-partname-mismatch',limit=10)
        check('handoff=pass' not in err,'negative boot reached handoff')
        print('negative=wrong-partname-rejected',flush=True)
        source=base/('lab8-qemu.ext4' if power_test else 'lab6-qemu.ext4')
        check(source.is_file() and not source.is_symlink() and source.stat().st_size==2304*1024**2,'bad FS input')
        with source.open('rb') as s:h=hashlib.file_digest(s,'sha256').hexdigest()
        check((base/'export.log').read_text().splitlines()[-1]==h+'  '+source.name,'filesystem digest')
        gpt(tmp/'lab.raw','userdata')
        append=newc([('lab-create',fixture,stat.S_IFREG|0o700)])
        bootstrap=rd+bytes(-len(rd)%4)+gzip.compress(append,mtime=0)
        run(tmp/'lab.raw',bootstrap,kernel,out/'setup.log','fixture_created=pass',source=source,limit=160)
        print('fixture=ready|scsi_logical=4096|root=ext4',flush=True)
        for i in range(2):
            s=run(tmp/'lab.raw',rd,kernel,out/f'boot-{i}.log','guest_assert_rc=0',limit=55)
            for token in ['guest_kernel='+info['version'],'handoff=pass|vg=sailfish|lv=root|sda33=userdata|pid1=systemd|sfos=5.3.0.26',
                          'integrated_qemu=verified|packages=795|kernel_modules=1393|mce_pm=available|suspend_requested=0']:
                check(s.count(token)==1,token)
            if power_test:
                check(s.count("qemu_memory=('normal',)|fd_count=2")==1,'MCE realtime gate')
            print(f'virt_boot={i}|initrd=unchanged|inventory=795|pid1=systemd',flush=True)
        report=dict(image=sha(kernel),ramdisk=sha(rd),fs=h,boots=2,wrong_label_rejected=True,systemd=True,
                    phone_boot=False,desktop=False,bootloader_executed=False)
        if power_test:report.update(mce_memory='normal',monitors=2)
        (out/'summary.json').write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main(Path(sys.argv[1]).resolve(),sys.argv[2])
