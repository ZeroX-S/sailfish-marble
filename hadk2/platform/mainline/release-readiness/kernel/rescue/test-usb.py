#!/usr/bin/env python3
"""Exercise USB recovery entirely within an isolated ARM virt guest.
Only the guest uses a synthetic ECM pair. No real /dev node or external
network appears in QEMU arguments. No generated SSH key leaves the guest.
"""
import argparse,stat,sys,gzip,subprocess,runpy,os,hashlib,json,re,tempfile
from pathlib import Path
here=Path(__file__).resolve().parent
q=here.parent/'transport'
virt=runpy.run_path(str(q/'virt.py'))
api=virt['builder']['api']
sha=virt['sha'];check=virt['check'];newc=virt['newc'];entries=api['entries']
ref=virt['builder']['pair']
pin='a3331646c4b2bbe3554dbeed1ac93c1d0bffa8a70576ae17ab9cabd4ed94ede6'
def unpack(file,expected=pin):
    blob=file.read_bytes()
    check(sha(blob)==expected,'wrong FIT')
    props=ref['properties'](blob)
    for name in ('ramdisk','kernel','fdt'):
        k='/images/'+name+'/'
        check(hashlib.sha256(props[k+'data']).digest()==bytes(props[k+'hash-1/value']),k)
    kernel=gzip.decompress(props['/images/kernel/data'])
    check(sha(kernel)==virt['builder']['IMAGE'],'kernel mismatch')
    return kernel,gzip.decompress(props['/images/ramdisk/data'])
early_ecm='5ba87c566185421e34acba9b18403faf917f38389921d2d2267ea4788484e6a1'
host_modules={
    'clean-fix':'0b1941945d592330b754cfacdf8d1dc1cdc11b8e0ab09364760facb023b60cf2',
    'delay-fix':'a772587687e7a3e74562355a10c7a92a1b4e0acf9e319d5bb512a42ddb59fff9',
    'delay':'edc0b03c4b7f2fe0667c716a9b671f0b57e3f1621e7db5a2db5c5ca1db619f86',
    'fix':'ccf0af78beb0408a816756a3aef01874f950b554e6cb840b789c1fa971b637b2',
    'trace':'164cbc92fa0524c314adc673f1b60c5b84db2033def6f9a0174a1368bb45b00d',
}
def fixture(d,ram,mode,early=False,trace=None):
    paths={k:b for k,h,b,m in entries(ram)}
    check(sha(paths['bin/dropbearmulti'])=='bca723779ec7b363cfa60cba61f6df23bc0a0d8ee9b1835eb5c48028cb3626f3','server')
    usb='android/marble-initrd/usb-witness'
    check(sha(paths[usb])==(early_ecm if early else '0f8c789c48d0934f1a5a1ca6a698d5dd99776a6ef628bfadd12feb31c2c83621'),usb)
    # Non-shipping fixture. Replace only the controller name, leave the
    # actual configfs setup, DHCP setup and recovery commands unchanged.
    items=[('lab',b'',stat.S_IFDIR|0o700)]
    def put(k,b):items.append((k,b,stat.S_IFREG|0o700))
    for k in ('recovery',usb):
        check(b'a600000.usb' in paths[k],k)
        put(k,paths[k].replace(b'a600000.usb',b'dummy_udc.0'))
    if mode in ('badinit','noloader'):
        dep=d.parent/'kernel-power-20261219/release-tree/lib/modules/7.2.8-marble-hadk2/modules.dep'
        check(sha(dep.read_bytes())=='9216fbd353e6d3c06af0aad313a316b71925c03292738c3ed7299970c47356df','dep')
        put('lab/modules.dep',dep.read_bytes())
    put('lab/scenario',(mode+'\n').encode())
    for name in ('lab-start','watch','host','lease','prepare-missing'):
        blob=(here/(name+'.sh')).read_bytes()
        if name=='watch' and mode=='reconnect':
            blob+=b'\n'+(here/'reconnect.sh').read_bytes()
        put('lab/'+name,blob)
    for name,h in [('client','1601eb708b5add84e657eb6a269b207a23de2d411f796984732285bfa30da90f'),
                   ('link-namespace','10178365f425b6956f330e696e8eea78e88fa7586decc2e5dec4d19a9456dab4')]:
        b=(d/name).read_bytes()
        check(sha(b)==h,name)
        put('lab/'+name,b)
    for h,n in (row.split() for row in (d/'modules.sha256').read_text().splitlines()):
        check(n.startswith('modules/') and '..' not in n,n)
        b=(d/n).read_bytes()
        check(sha(b)==h and b'vermagic=7.2.8-marble-hadk2 ' in b,n)
        if trace and n=='modules/usbnet.ko':
            b=(d/(trace+'.ko')).read_bytes()
            check(sha(b)==host_modules[trace],'diagnostic module')
        if n=='modules/usbnet.ko':put('lab/host-module',sha(b).encode()+b'\n')
        put('lab/'+Path(n).name,b)
    return gzip.compress(ram,mtime=0,compresslevel=1)+gzip.compress(newc(items),mtime=0,compresslevel=1)
def run(kernel,rd,log,mode):
    with tempfile.TemporaryDirectory(dir=log.parent) as path:
        d=Path(path);disk=d/'fixture.raw';(d/'Image').write_bytes(kernel);(d/'initramfs').write_bytes(rd)
        virt['gpt'](disk,'other' if mode=='wrong' else 'userdata')
        args=['qemu-system-aarch64','-machine','virt,accel=hvf','-cpu','host','-smp','2','-m','1536','-nodefaults',
              '-no-reboot','-display','none','-serial','stdio','-monitor','none','-nic','none','-kernel',str(d/'Image'),
              '-initrd',str(d/'initramfs'),'-append','console=ttyAMA0 panic=-1 loglevel=6 rdinit=/lab/lab-start rootfstype=ramfs marble_rescue_lab=1']
        if mode!='absent':
            args+=['-device','virtio-scsi-pci,id=lab','-drive',f'file={disk},if=none,id=fixture,format=raw,snapshot=on',
              '-device','scsi-hd,drive=fixture,bus=lab.0,serial=MARBLEVIRT01,logical_block_size=4096,physical_block_size=4096']
        try:
            r=subprocess.run(args,capture_output=True,text=True,stdin=subprocess.DEVNULL,timeout=110 if mode in ('absent','reconnect') else 46)
            data=r.stdout+r.stderr
        except subprocess.TimeoutExpired as e:
            data=((e.stdout or b'')+(e.stderr or b'')).decode(errors='replace')
            data+='\nqemu_timeout=1\n'
        data='\n'.join(l for l in data.splitlines() if 'ssh-ed25519 ' not in l and 'Fingerprint:' not in l)+'\n'
        data=re.sub(r'(?i)serialnumber: .*','serialnumber: <omitted>',data)
        log.write_text(data)
        return data
if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--candidate')
    parser.add_argument('--trace-host',choices=host_modules,nargs='?',const='trace')
    parser.add_argument('work',type=Path);parser.add_argument('name')
    parser.add_argument('mode',choices=['wrong','absent','empty','nofs','noinit','noexec','nosfos','wrongrelease','noabi','badabi','badinit','noloader','reconnect'])
    args=parser.parse_args();os.umask(0o077)
    check(re.fullmatch('[a-zA-Z0-9-]+',args.name),'invalid test path')
    d=args.work.resolve();log=d/(args.name+'.log')
    check(not log.exists(),'provide a fresh run name')
    early=False
    if args.candidate:
        folder=d/args.candidate
        check(folder.resolve().parent==d,'invalid output')
        report=json.loads((folder/'report.json').read_text())
        kernel,ram=unpack(folder/'offline-only.fit.bin',report['fit'])
        old=unpack(d.parent/'boot-candidate-20261219/candidate/offline-only.fit.bin')[1]
        early='android/marble-initrd/usb-witness' in report['changed']
        protect=report['changed']['init']==sha((here/'init').read_bytes())
        runpy.run_path(str(here/'pack.py'))['verify'](old,ram,early,protect)
    else:kernel,ram=unpack(d.parent/'boot-candidate-20261219/candidate/offline-only.fit.bin')
    data=run(kernel,fixture(d,ram,args.mode,early,args.trace_host),log,args.mode)
    print('\n'.join(data.splitlines()[-12:]))
    if 'rescue_lab_rc=0' not in data or 'controlled_host=pass' not in data:sys.exit(1)
    if args.candidate and args.mode!='reconnect':
        verify=runpy.run_path(str(here/'verify.py'))
        verify['scenario'](data,args.mode)
        if protect and args.mode=='badabi':
            for name in ('home','previous'):
                verify['exact'](data,'protected=/dev/mapper/sailfish-'+name+'|ro=1')
    if args.mode=='reconnect':
        check(data.count('servers_unchanged=1')==2 and data.count('controlled_host=pass')==3,'incomplete reconnect')
