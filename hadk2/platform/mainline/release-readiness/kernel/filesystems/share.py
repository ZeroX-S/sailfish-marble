"""Exercise client drivers only on a RAM-backed, disconnected Linux guest."""
from pathlib import Path
import sys,os,hashlib,tarfile,stat,gzip,runpy,re,subprocess,tempfile
here=Path(__file__).resolve().parent
local=runpy.run_path(str(here/'run.py'))
sha=local['sha'];check=local['check']
def main(d,kind,number):
    check(kind in ('smb','nfs') and re.fullmatch(r'[0-9]+',number),'case')
    os.umask(0o077)
    log=d/(kind+number+'.log')
    check(not log.exists(),'new evidence required')
    pin=(d/'server-files.sha256').read_bytes()
    check(sha(pin)=='9e29ff037a3eff30eb2890a84c2c9d236eb77a16a0bbf50a1a8e2a7c9ca8f33b','library inventory')
    manifest={k:h for h,k in (line.split() for line in pin.decode().splitlines())}
    files=[row for row in local['ramdisk'](d.parent) if row[0]!='init']
    files.extend([('init',(here/'share.sh').read_bytes(),0o100700),('phase',kind.encode(),0o100400)])
    dirs={k for k,_,v in files if stat.S_ISDIR(v)}
    with tarfile.open(d/'servers.tar.gz') as t:
        for i in t:
            key=i.name
            check(i.isfile() and key in manifest,key)
            for part in reversed(Path(key).parents):
                if str(part)!='.' and str(part) not in dirs:
                    files.append((str(part),b'',0o40755));dirs.add(str(part))
            data=t.extractfile(i).read()
            check(sha(data)==manifest.pop(key),key)
            files.append((key,data,stat.S_IFREG|(0o755 if key=="lib/ld-linux-aarch64.so.1" else i.mode)))
    check(not manifest,'missing dependency')
    image=d.parent/'kernel-power-20261219/release-tree/metadata/Image'
    check(sha(image.read_bytes())=='5a6c14eb70697d5e1483cdae6019ab031ef87d9ce1cf4637161006105478fde0','kernel')
    with tempfile.TemporaryDirectory(dir=d) as tmp:
        rd=Path(tmp)/'rd'
        rd.write_bytes(gzip.compress(local['api']['newc'](files),mtime=0,compresslevel=1))
        args=['qemu-system-aarch64','-machine','virt,accel=hvf','-cpu','host','-smp','2','-m','1536','-nodefaults',
              '-no-reboot','-display','none','-serial','stdio','-monitor','none','-nic','none','-kernel',str(image),
              '-initrd',str(rd),'-append','console=ttyAMA0 panic=-1 loglevel=5 rdinit=/init rootfstype=ramfs marble_share_lab=1']
        with log.open('xb') as fd:
            proc=subprocess.run(args,stdin=subprocess.DEVNULL,stdout=fd,stderr=subprocess.STDOUT,timeout=60)
        text=log.read_text(errors='replace')
        check(proc.returncode==0 and text.splitlines().count('share_rc=0')==1 and 'deleted=1|mounts=0' in text,log)
        print(kind+'=passed')
if __name__=='__main__':main(Path(sys.argv[1]).resolve(),*sys.argv[2:])
