"""Two new instances of a guest with a private persistent quota image."""
import sys,os,gzip,hashlib,re,tempfile,subprocess,runpy,shutil
from pathlib import Path
here=Path(__file__).resolve().parent
api=runpy.run_path(str(here.parent/'kernel/rebuild/qemu-smoke.py'))
fit=runpy.run_path(str(here.parent/'kernel/rebuild/early-modules.py'))
check=api['require'];sha=api['sha']
def main(d,number):
    os.umask(0o077)
    check(re.fullmatch(r'[0-9]+',number),'run number')
    out=d/('guest'+number);out.mkdir()
    w=d.parent
    r=w/'kernel-power-20261219/release-tree/metadata/Image'
    check(sha(r.read_bytes())=='5a6c14eb70697d5e1483cdae6019ab031ef87d9ce1cf4637161006105478fde0','kernel')
    raw=fit['fit_inputs'](w/'audio-v9-lifecycle-20261217/paired-boot-development/paired-audio-fit.itb')[0]
    b=next(b for n,h,b,m in fit['entries'](raw) if n=='bin/busybox')
    check(sha(b)=='52151e7f322f926b64049cdaa1410dc3ea6485525e0624b05813791c219ae933','busybox')
    policy=(d/'guest-policy').read_bytes();packed=d/'blank.ext4.gz'
    check(sha(policy)=='9c25cce41e3567e97d27770057fff1fbd23155a380d1c23ce739406634afed3e','test tool')
    check(sha(packed.read_bytes())=='d4342be956ea61a093255f641db52b3b855d9e00d0cc38bac9f0e953d7468bfc','media')
    with tempfile.TemporaryDirectory(dir=out) as scratch:
        t=Path(scratch);disk=t/'blank.ext4'
        with gzip.open(packed,'rb') as f,disk.open('xb') as dst:shutil.copyfileobj(f,dst,1<<20)
        with disk.open('rb') as f:check(hashlib.file_digest(f,'sha256').hexdigest()=='f16d9107348e81c5bc4eae0c8dd67f49df88d9d2d54d5cef5d73219193d2c231','ext4')
        for phase in ('create','verify'):
            rd=t/'initramfs'
            check(not disk.is_symlink() and disk.is_file() and disk.stat().st_nlink==1,'fixture path')
            items=[(k,b'',0o40755) for k in ('proc','dev','sys','home','bin')]
            items.extend([('init',(here/'guest.sh').read_bytes(),0o100700),('bin/busybox',b,0o100755),
                      ('guest-policy',policy,0o100700),('stage',phase.encode(),0o100400)])
            rd.write_bytes(gzip.compress(api['newc'](items),mtime=0))
            args=['qemu-system-aarch64','-machine','virt,accel=hvf','-cpu','host','-smp','2','-m','1280','-nodefaults',
                  '-no-reboot','-display','none','-serial','stdio','-monitor','none','-nic','none','-kernel',str(r),
                  '-initrd',str(rd),'-append','console=ttyAMA0 panic=-1 loglevel=5 rdinit=/init rootfstype=ramfs marble_quota_lab=1',
                  '-drive',f'file={disk},format=raw,if=none,id=lab','-device','virtio-blk-pci,drive=lab,serial=marble-quota-virt']
            log=out/(phase+'.log')
            with log.open('xb') as f:rc=subprocess.run(args,stdout=f,stderr=subprocess.STDOUT,stdin=subprocess.DEVNULL,timeout=35).returncode
            s=log.read_text()
            print(s,flush=True)
            check(rc==0 and 'quota_rc=0' in s and 'unmount=pass' in s and 'reboot: Power down' in s and 'Kernel panic' not in s,log)
if __name__=='__main__':main(Path(sys.argv[1]).resolve(),sys.argv[2])
