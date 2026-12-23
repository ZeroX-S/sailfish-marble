"""Check the complete, transferred offline build. No connection or device needed."""
import hashlib,json,re,sys,runpy
from pathlib import Path
def require(ok,detail):
    if not ok: raise ValueError(detail)
def sha(path): return hashlib.sha256(path.read_bytes()).hexdigest()
d=Path(sys.argv[1]).resolve()
lib=d/'release-tree'
version='7.2.8-marble-hadk1'
tree=lib/'lib/modules'/version
m=lib/'metadata'
read=lambda x:(d/x).read_text()
hashes=runpy.run_path(str(Path(__file__).with_name('read-transfer.py')))['verify'](d)
info=json.loads((lib/'coverage.json').read_text())
plan=json.loads(read('preview.json'))
require(info['release']==version and info['covered']==138 and not info['device_tested'],'scope')
require(info['module_count']==plan['expected_total']==len(info['by_name']),'total')
require(info['builtins_for_live']==['overlay'],'builtins')
require(sha(m/'.config')==sha(d/'obj/.config'),'new config differs')
require((m/'board-config.diff').read_bytes()==b'','config drift')
require((d/'depmod-system.log').read_bytes()==(d/'depmod-crc.log').read_bytes()==b'','depmod')
require('board_result=0' in read('follow.log') and 'result=0' in read('build.log'),'build statuses')
require('loader_stage=verified' in read('staging.log'),'loader coverage')
require('checks=25' in read('image-compat.log'),'image config')
running=(tree/'modules.dep').read_text().splitlines()
require(len(running)==info['module_count'],'modules.dep incomplete')
for name,line in info['by_name'].items():
    require(hashes[str((tree/line['path']).relative_to(lib))]==line['sha256'],name)
symvers=[line.split() for line in (lib/'Module.symvers').read_text().splitlines()]
symbols={r[1]:int(r[0],16) for r in symvers}
require(len(symbols)==len(symvers) and symbols['module_layout']!=0,'duplicate or missing symbols')
checks=re.search(r'modules=(\d+)\|kernel_imports=(\d+)\|crc_mismatches=(\d+)\|fully_matched_kernel_imports=(\d+)\|imports_outside_vmlinux=(\d+)',read('board-crcs.log'))
total,imports,mismatched,matched,outside=map(int,checks.groups())
require(total==matched==info['module_count'] and imports>total and not mismatched and not outside,'module ABI')
require(sum(l.startswith('WARNING:') for l in read('board-check.log').splitlines())==26 and 'ERROR:' not in read('board-check.log'),'mer check')
early=json.loads(read('early-rebuilt.json'))
require(early['built'] and early['other_entries_unchanged'] and len(early['new_modules'])==19,'ramdisk')
require(all(early['new_modules'][k]!=v for k,v in early['early_modules'].items()),'old early module retained')
for tag,path in [('base-only/guest.json',d/'base-only/arch/arm64/boot/Image'),('guest-final.json',m/'Image')]:
    smoke=json.loads(read(tag))
    require(smoke['image']==sha(path) and smoke['loaded']==20 and smoke['old_module_rejected'] and smoke['invalid_layout_crc_rejected'],'qemu')
    require(smoke['order']==early['ordered'] and not smoke['network'] and not smoke['device_boot'],'qemu scope')
report=json.loads(read('migration.json'))
require(report['bundled_files']==98 and report['module_references']==148 and report['staged'] and not report['phone_install'],'migration')
require(len(read('root-candidate.sha256').splitlines())==157,'staging count')
require('offline_rpm=pass' in read('package.log') and 'install_verify_erase=pass' in read('package.log'),'rpm')
phone=read('phone-rpm.log')
for text in ('production_transaction=simulation_pass','temporary_root=verified|modules=1393|case_distinct=pass',
             'erase=pass|phone_install=0|module_insertion=0|device_boot=0','cleanup=0','phone_probe_exit=0'):
    require(text in phone,'phone RPM trial')
rpm,=list((d/'packaging').glob('*.rpm'))
for line in read('packaging/SHA256SUMS').splitlines():
    h,p=line.split('  ',1)
    require(sha(d/'packaging'/p)==h,p)
print(json.dumps(dict(release=version,kernel_sha256=sha(m/'Image'),rpm_sha256=sha(rpm),symbols=len(symbols),
    modules=total,crc_checks=imports,crc_mismatches=mismatched,missing_imports=outside,previously_loaded_names=info['covered'],
    overlays_built_in=info['builtins_for_live'],ramdisk_modules=19,early_guest_loads=20,service_guards=report['exact_guards'],
    package_checks=report['module_references'],loader_staging=True,board_rpm_assembly=False,isolated_module_rpm=True,phone_tmpfs_verified=True,
    physical_boot=False,phone_changed=False,full_release=False),indent=2))
