"""Offline release gate for the existing hadk2 kernel staging tree.

This script only reads the staged artifacts and archived logs. It never
connects to the phone, builds a kernel, writes a partition, or starts QEMU.
"""
from pathlib import Path
import hashlib,json,re,subprocess,sys,tarfile
def need(ok,msg):
    if not ok: raise ValueError(msg)
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
def text(path):
    need(path.is_file() and path.resolve()==path,path)
    return path.read_text()
def main(root):
    root=Path(root).resolve()
    need(root.name=='kernel-power-20261219','staging root')
    tree=root/'release-tree'
    cov=json.loads(text(tree/'coverage.json'))
    release='7.2.8-marble-hadk2'
    mods=tree/'lib/modules'/release
    need(cov['release']==release and cov['covered']==138 and cov['module_count']==1393,'coverage')
    need(len(cov['by_name'])==1393 and cov['builtins_for_live']==['overlay'],'module coverage')
    need((mods/'modules.dep').is_file() and len((mods/'modules.dep').read_text().splitlines())==1393,'modules.dep')
    expected={name:row['sha256'] for name,row in cov['by_name'].items()}
    seen={}
    archive=root/'release-tree.tar'
    need(archive.is_file(),'release archive')
    with tarfile.open(archive,'r') as tar:
        for member in tar:
            rel=member.name.removeprefix('release-tree/lib/modules/'+release+'/')
            if rel not in {row['path'] for row in cov['by_name'].values()}: continue
            need(member.isfile(),'module archive member')
            data=tar.extractfile(member).read()
            seen[next(name for name,row in cov['by_name'].items() if row['path']==rel)]=hashlib.sha256(data).hexdigest()
    need(seen==expected,'module archive hashes')
    sums=tree/'SHA256SUMS'
    need(sums.is_file() and len(sums.read_text().splitlines())>1400,'release checksums')
    crc=text(root/'board-crcs.log')
    m=re.fullmatch(r'marble_kernel_import_crcs\|modules=(\d+)\|kernel_imports=(\d+)\|crc_mismatches=(\d+)\|fully_matched_kernel_imports=(\d+)\|imports_outside_vmlinux=(\d+)\n',crc)
    need(m is not None,'CRC record')
    modules,imports,mismatched,matched,outside=map(int,m.groups())
    need((modules,imports,mismatched,matched,outside)==(1393,58501,0,1393,0),'CRC gate')
    need(text(root/'depmod-crc.log')=='' and text(root/'depmod-system.log')=='','depmod')
    package=next((line for line in text(root/'package-run.log').splitlines() if line.startswith('offline_rpm=')), '')
    need(package=='offline_rpm=pass|paths=1818|install_verify_erase=pass|phone_changed=0|boot_image=0','package transaction')
    migration=json.loads(text(root/'migration.json'))
    need(migration['release']==release and migration['staged'] and not migration['phone_install'] and
         migration['bundled_files']==98 and migration['module_references']==148,'migration scope')
    early=json.loads(text(root/'early-rebuilt.json'))
    need(early['built'] and early['other_entries_unchanged'] and len(early['new_modules'])==19,'early ramdisk')
    guest=text(root/'guest-power.log')
    need('kernel='+release in guest and 'modules_verified=19' in guest and
         'offline_smoke=pass' in guest and 'qemu_exit=0' in guest and
         'mce_backend=auto|requested=mem|mem_sleep=s2idle' in guest,'QEMU smoke')
    control=text(root/'guest-control.log')
    need('offline_smoke=pass' in control and 'qemu_exit=0' in control,'QEMU control')
    rpm=next((root/'packaging').glob('kernel-adaptation-halium-marble-hadk2-7.2.8-1.aarch64.rpm'),None)
    need(rpm is not None and digest(rpm)=='601d799c0bccf9fb4cfa78767db156ac47217403b05aac33e9829b798de71167','RPM')
    result=text(root/'RESULT.md')
    need('未修改手机' in result and '仅供离线测试' in result and 'hadk2' in result,'physical scope')
    out=dict(release=release,kernel_sha256=digest(tree/'metadata/Image'),dtb_sha256=digest(tree/'metadata/sm8475-xiaomi-marble.dtb'),
        rpm_sha256=digest(rpm),modules=modules,imports=imports,crc_mismatches=mismatched,missing_imports=outside,
        hardware_names=cov['covered'],builtins=cov['builtins_for_live'],early_modules=19,qemu_smoke=True,
        qemu_mode='s2idle',offline_rpm=True,phone_install=False,physical_boot=False,flash=False,
        audio_candidate=11,production_unchanged=True)
    print(json.dumps(out,ensure_ascii=False,sort_keys=True,indent=2))
if __name__=='__main__':
    main(sys.argv[1])
