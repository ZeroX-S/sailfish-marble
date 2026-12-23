#!/usr/bin/env python3
"""Isolated HVF guest, seven disposable images, three boots. No host network."""
import hashlib,sys,runpy,os,gzip,struct,subprocess,re,tarfile,tempfile,stat
from pathlib import Path
here=Path(__file__).resolve().parent
api=runpy.run_path(str(here.parent/'rebuild/qemu-smoke.py'))
sha=api['sha'];check=api['require']
filesystems=('btrfs','f2fs','udf','exfat','ntfs3','vfat','ext4')
mods='libarc4 nls_ucs2_utils cifs_md4 netfs cifs udf exfat ntfs3 fuse cuse'.split()
release='7.2.8-marble-hadk2'
payload=b''.join(hashlib.sha256(struct.pack('>I',i)).digest() for i in range(4097))
def ramdisk(w):
    r=w/'kernel-power-20261219'
    sums=(r/'release-tree/SHA256SUMS').read_bytes()
    check(sha(sums)=='04957995ef776b5ca9bcd0b22b6cbc834be28635221ee27bffa145c8e57eb82b','kernel manifest')
    src=runpy.run_path(str(here.parent/'rebuild/early-modules.py'))
    raw,_,_=src['fit_inputs'](w/'audio-v9-lifecycle-20261217/paired-boot-development/paired-audio-fit.itb')
    bb=next(b for f,h,b,m in src['entries'](raw) if f=='bin/busybox')
    check(sha(bb)=='52151e7f322f926b64049cdaa1410dc3ea6485525e0624b05813791c219ae933','bb')
    items=[(n,b'',stat.S_IFDIR|0o755) for n in ('dev','proc','sys','mnt','modules','bin','tmp')]
    def put(n,v):items.append((n,v,stat.S_IFREG|0o700))
    put('init',(here/'guest.sh').read_bytes())
    put('bin/busybox',bb);put('probe',payload);put('sha',sha(payload).encode())
    put('order',(''.join(n+'\n' for n in mods)).encode())
    manifest={f:h for h,f in (line.split() for line in sums.decode().splitlines())}
    with tarfile.open(r/'release-tree.tar','r:') as a:
        for m in mods:
            names=[p for p in manifest if p.endswith('/'+m+'.ko')]
            check(len(names)==1,m)
            name=names[0];data=a.extractfile('release-tree/'+name).read()
            check(sha(data)==manifest[name] and ('vermagic='+release+' ').encode() in data,name)
            put('modules/'+m+'.ko',data)
    return items
def run(d,tag):
    os.umask(0o077)
    out=d/tag
    check(re.fullmatch(r'run[0-9]+',tag),'tag')
    out.mkdir()
    media=d/'media.tar.gz'
    check(sha(media.read_bytes())=='d229ed26fcb70ae7ac0987a961581f4867991515e4d55dc1fc161942504c837c','media')
    image=d.parent/'kernel-power-20261219/release-tree/metadata/Image'
    check(sha(image.read_bytes())=='5a6c14eb70697d5e1483cdae6019ab031ef87d9ce1cf4637161006105478fde0','kernel')
    items=ramdisk(d.parent)
    with tempfile.TemporaryDirectory(dir=out) as temp:
        p=Path(temp)
        subprocess.run(['tar','-xf',media,'-C',p],check=True)
        drives=[]
        for f in filesystems:
            file=p/(f+'.raw')
            check(file.is_file() and not file.is_symlink() and file.stat().st_size==256*1024**2,'disk')
            with file.open('rb') as inp:h=hashlib.file_digest(inp,'sha256').hexdigest()
            check(h+'  '+file.name in (p/'SHA256SUMS').read_text().splitlines(),f)
            drives.extend(['-drive',f'file={file},format=raw,if=none,id={f}','-device',f'virtio-blk-pci,drive={f},serial=marble-test-{f}'])
        for phase in ('write','read','clean'):
            rd=p/'initrd'
            rd.write_bytes(gzip.compress(api['newc'](items+[('phase',phase.encode(),stat.S_IFREG|0o400)]),mtime=0))
            argv=['qemu-system-aarch64','-machine','virt,accel=hvf','-cpu','host','-smp','2','-m','1536','-nodefaults',
                  '-no-reboot','-display','none','-serial','stdio','-monitor','none','-nic','none','-kernel',str(image),
                  '-initrd',str(rd),'-append','console=ttyAMA0 panic=-1 loglevel=4 rdinit=/init rootfstype=ramfs marble_fs_lab=1',*drives]
            log=out/(phase+'.log')
            with log.open('xb') as fd:
                rc=subprocess.run(argv,stdin=subprocess.DEVNULL,stdout=fd,stderr=subprocess.STDOUT,timeout=70).returncode
            s=log.read_text(errors='replace')
            check(rc==0 and 'fs_rc=0' in s and s.count('verified=')==7 and 'lab=ok' in s,log)
            print('passed='+phase,flush=True)
if __name__=='__main__':run(Path(sys.argv[1]).resolve(),sys.argv[2])
