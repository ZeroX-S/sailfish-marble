"""QEMU only. Build a scratch initramfs using BusyBox and modules; no physical
disks, network, user data, Android partitions or watchdog devices are attached."""
from pathlib import Path
import argparse,sys,hashlib,os,runpy,gzip,struct,subprocess,stat,tempfile,re,json

RELEASE='7.2.8-marble-hadk1'
def require(cond,msg):
    if not cond: raise ValueError(msg)
def sha(data):return hashlib.sha256(data).hexdigest()
def newc(entries):
    out=bytearray()
    for ino,(name,data,mode) in enumerate(entries+[('TRAILER!!!',b'',0)],1):
        name=name.encode()+b'\0'
        fields=[ino,mode,0,0,1,0,len(data),0,0,0,0,len(name),0]
        out+=b'070701'+''.join(f'{val:08x}' for val in fields).encode()+name
        out+=bytes(-len(out)%4)
        out+=data
        out+=bytes(-len(out)%4)
    out+=bytes(-len(out)%512)
    return bytes(out)
init='''#!/bin/busybox sh
set -eu
b(){ /bin/busybox "$@"; }
done_power(){
 rc=$?
 trap - EXIT
 echo "qemu_exit=$rc"
 b poweroff -f
}
trap done_power EXIT
b mount -t proc proc /proc
b mount -t sysfs sysfs /sys
b mount -t devtmpfs devtmpfs /dev
echo "kernel=$(b uname -r)"
[ "$(b uname -r)" = 7.2.8-marble-hadk1 ]
b mount -t cgroup2 none /sys/fs/cgroup
b grep -qw memory /sys/fs/cgroup/cgroup.controllers
b grep -q "^some " /proc/pressure/memory
b grep -q "^full " /proc/pressure/memory
echo 'cgroup2=memory|psi=present'
b mount -t tmpfs tmpfs /tmp
b mkdir /tmp/upper /tmp/work /tmp/base /tmp/view
echo old >/tmp/base/item
b mount -t overlay overlay -o lowerdir=/tmp/base,upperdir=/tmp/upper,workdir=/tmp/work /tmp/view
[ "$(b cat /tmp/view/item)" = old ]
echo new >/tmp/view/item
[ "$(b cat /tmp/base/item)" = old ]
[ "$(b cat /tmp/upper/item)" = new ]
b umount /tmp/view
echo overlay_copyup=pass
if b insmod /old/evdev.ko 2>/tmp/why;then echo invalid_old_accepted=1;exit 4;fi
[ ! -e /sys/module/evdev ]
b cat /tmp/why
b grep -Fxq '# CONFIG_MODULE_FORCE_LOAD is not set' /expected-config
echo old_evdev=refused
if b insmod /badcrc/evdev.ko 2>/tmp/bad;then exit 7;fi
[ ! -e /sys/module/evdev ]
b cat /tmp/bad
b dmesg | b grep -F 'evdev: disagrees about version of symbol module_layout'
echo altered_crc_evdev=refused
b insmod /modules/evdev.ko
[ -d /sys/module/evdev ]
echo evdev=inserted
count=0
while read -r name;do
 module=$(echo "${name%.ko}"|b tr '-' '_')
 b insmod "/modules/$name"
 [ -d "/sys/module/$module" ]
 count=$((count+1))
 echo "loaded=$name"
done </modules.load
echo "modules_verified=$count"
if b dmesg | b grep -vF 'evdev: disagrees about version of symbol module_layout' | b grep -E 'BUG: |Kernel panic|Oops: |Unknown symbol|disagrees about version of symbol|WARNING: CPU:';then exit 5;fi
echo offline_smoke=pass
'''
def bad_crc(blob):
    # A temporary negative control confined to the diskless test guest.
    data=bytearray(blob)
    offset,=struct.unpack_from('<Q',blob,40)
    size,count,strings=struct.unpack_from('<HHH',blob,58)
    def header(n):return struct.unpack_from('<IIQQQQIIQQ',blob,offset+size*n)
    h=header(strings)
    names=blob[h[4]:h[4]+h[5]]
    hits=0
    for i in range(count):
        sec=header(i)
        if names[sec[0]:].partition(b'\0')[0]!=b'__versions':continue
        for j in range(sec[4],sec[4]+sec[5],64):
            if blob[j+8:j+64].partition(b'\0')[0]==b'module_layout':
                data[j]^=1;hits+=1
    require(hits==1 and sum(x!=y for x,y in zip(data,blob))==1,'single CRC change')
    return bytes(data)
def main(args):
    release=args.kernel_release
    script=init.replace(RELEASE,release)
    pm_expected=''
    cmdline="console=ttyAMA0 earlycon=pl011,mmio,0x09000000 rdinit=/init panic=-1 loglevel=5"
    api=runpy.run_path(str(Path(__file__).with_name('early-modules.py')))
    data,_,_=api['fit_inputs'](args.fit)
    parts={name:v for name,h,v,mode in api['entries'](data) if name in ('bin/busybox','android/marble-initrd/modules.load')}
    bb=parts['bin/busybox']
    require(sha(bb)=='52151e7f322f926b64049cdaa1410dc3ea6485525e0624b05813791c219ae933','test shell')
    require(sha(args.old.read_bytes())=='310fac90843462d582681a723f8d93a58ea8f457536e84b6cd950d116ef0eb92','old evdev')
    require(not api['elf_versions'](args.old.read_bytes()),'old evdev should predate symbol CRCs')
    image=args.image.read_bytes()
    import zlib
    start=image.index(b'IKCFG_ST')+8
    cfg=zlib.decompress(image[start:],31)
    require(b'CONFIG_MODVERSIONS=y' in cfg and b'# CONFIG_MODULE_FORCE_LOAD is not set' in cfg,'bad config')
    images=[(dir,b'',stat.S_IFDIR|0o755) for dir in ['bin','proc','sys','dev','tmp','modules','old','badcrc']]
    if args.mce_test:
        probe=args.mce_test.read_bytes()
        require(sha(probe)=='74ad5ed649bd5dba1786797870f4222ebaa48f870c0483a3f78b1e445049f117','unrecognized MCE test')
        images.append(('bin/mce-guest',probe,stat.S_IFREG|0o755))
        cmdline+=' marble_pm_guest=1'
        script=script.replace('echo offline_smoke=pass','/bin/mce-guest\necho offline_smoke=pass')
        enabled=release=='7.2.8-marble-hadk2'
        for name in (b'CONFIG_PM_AUTOSLEEP',b'CONFIG_PM_WAKELOCKS'):
            require(((name+b'=y') in cfg.splitlines())==enabled,name)
        pm_expected=('mce_backend=auto|requested=mem|mem_sleep=s2idle|autosleep=off-freeze-off|guard=released|timed_lock=expired|suspends=0'
                     if enabled else 'mce_backend=none|missing=3')
    images+=[('bin/busybox',bb,stat.S_IFREG|0o755),('init',script.encode(),stat.S_IFREG|0o755),('old/evdev.ko',args.old.read_bytes(),stat.S_IFREG|0o644)]
    order=parts['android/marble-initrd/modules.load'].decode().splitlines() if args.full else []
    if args.full:require(len(order)==19 and len(set(order))==19,'bad early list')
    required=order+['evdev.ko']
    index={p.name:p for p in args.modules.rglob('*.ko') if p.name in required}
    require(len(index)==len(required),sorted(set(required)-set(index)))
    for name in required:
        blob=index[name].read_bytes()
        require(api['elf_versions'](blob) and b'vermagic='+release.encode()+b' ' in blob,name)
        images.append(('modules/'+name,blob,stat.S_IFREG|0o644))
    images.append(('badcrc/evdev.ko',bad_crc(index['evdev.ko'].read_bytes()),stat.S_IFREG|0o644))
    images.append(('expected-config',cfg,stat.S_IFREG|0o644))
    images.append(('modules.load',''.join(n+'\n' for n in order).encode(),stat.S_IFREG|0o644))
    with tempfile.TemporaryDirectory() as tmp:
        root=Path(tmp)/'guest.cpio.gz'
        root.write_bytes(gzip.compress(newc(images),mtime=0))
        command=['qemu-system-aarch64','-machine','virt,accel=hvf','-cpu','host','-smp','2','-m','1536',
                 '-nodefaults','-display','none','-serial','stdio','-monitor','none','-nic','none',
                 '-no-reboot','-kernel',str(args.image),'-initrd',str(root),'-append',
                 cmdline]
        try:
            r=subprocess.run(command,capture_output=True,text=True,timeout=70)
            output=r.stdout+r.stderr
            args.log.write_text(output)
        except subprocess.TimeoutExpired as e:
            args.log.write_bytes((e.stdout or b'')+(e.stderr or b''))
            raise
        require(r.returncode==0,r.returncode)
        for token in ('kernel='+release,'cgroup2=memory|psi=present','overlay_copyup=pass','old_evdev=refused','evdev=inserted',
                      f'modules_verified={len(order)}','offline_smoke=pass','qemu_exit=0'):
            require(token in output,token)
        require("'/old/evdev.ko': invalid module format" in output.lower(),'old release rejection')
        require("'/badcrc/evdev.ko': invalid module format" in output.lower() and
                'evdev: disagrees about version of symbol module_layout' in output and
                'altered_crc_evdev=refused' in output,'CRC rejection')
        require(re.findall(r'^loaded=(.+)$',output,re.M)==order,'sequence')
        extra={}
        if args.mce_test:
            require(output.splitlines().count(pm_expected)==1,'MCE backend mismatch')
            extra.update(mce=pm_expected,guest_probe=sha(probe),kernel_release=release)
        print(json.dumps(dict(**extra,image=sha(args.image.read_bytes()),scope='qemu-virt-only',loaded=len(order)+1,order=order,
                              network=False,media=False,old_module_rejected=True,invalid_layout_crc_rejected=True,device_boot=False),indent=2))
if __name__=='__main__':
    p=argparse.ArgumentParser()
    for k in ['fit','image','modules','old','log']:p.add_argument(k,type=Path)
    p.add_argument('--full',action='store_true')
    p.add_argument('--kernel-release',choices=(RELEASE,'7.2.8-marble-hadk2'),default=RELEASE)
    p.add_argument('--mce-test',type=Path)
    main(p.parse_args())
