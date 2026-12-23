#!/usr/bin/env python3
"""Lightweight replay of the comparison ledger and interrupted build receipts.
For a full read of both captured tarballs use binary-diff.py on a suitable host.
"""
import collections,csv,hashlib,json,re,sys
from pathlib import Path
here=Path(__file__).resolve().parent
def check(ok,why):
    if not ok:raise ValueError(why)
def load(path):
    return json.loads(path.read_text())
def sha(path):
    with path.open('rb') as fd:return hashlib.file_digest(fd,'sha256').hexdigest()
def difference(entry):
    check(re.fullmatch('[0-9a-f]{40}',entry['old']) and re.fullmatch('[0-9a-f]{40}',entry['new']),'note format')
    check(entry['offset']>=16 and entry['old']!=entry['new'],'unchanged/invalid note')
    return sum(x!=y for x,y in zip(bytes.fromhex(entry['old']),bytes.fromhex(entry['new'])))
def verify(d):
    base=d.parent/'kernel-power-20261219'
    source=d/'direct'
    second=source/'power-abi'
    diff=source/'comparison.json'
    check(sha(diff)=='88a707dc778dfb03e4d56f6f8e61f6c68f876ecf27f7660d09e4609f8ff8e64c','comparison report')
    report=load(diff)
    ref=base/'release-tree'
    check(sha(ref/'SHA256SUMS')==report['baseline_manifest'] and not report['identical_manifest'],'original manifest')
    expected={s[66:]:s[:64] for s in (ref/'SHA256SUMS').read_text().splitlines()}
    allmods={s for s in expected if s.endswith('.ko')}
    changed=report['module_changes'];names={e['path'] for e in changed}
    check(len(expected)==1416 and len(allmods)==1393 and len(changed)==len(names)==1382 and names<=allmods,'module index')
    check(len(allmods-names)==report['identical_modules']==11,'identical')
    check(all(difference(row)==row['bytes'] for row in changed),'module note offsets')
    image=report['image']
    check(expected['metadata/Image']==image['original'] and image['original']!=image['rebuild'],'kernel')
    check(sorted(image['notes'])==['image','vdso32','vdso64'] and
          sum(difference(row) for row in image['notes'].values())==image['changed_bytes']==59,'image ledger')
    check(report['other_changes']==['coverage.json','metadata/Image','metadata/board-check.log'] and
          not report['passed_hardware'] and not report['same_payload_bytes'] and report['same_module_abi'],'scope')
    check(sha(source/'patch-order.sha256')==sha(here.parent/'rebuild/patch-order.sha256'),'patch list')
    check((source/'restore.log').read_text().splitlines()[-1]=='patches_applied=40','source patches')
    for path in ['board-coverage.log','board-crcs.log','power.diff','depmod-crc.log','depmod-system.log']:
        check((second/path).read_bytes()==(base/path).read_bytes(),path)
    for k in ['depmod-system.log','depmod-crc.log']: check((second/k).stat().st_size==0,k)
    check((second/'board-crcs.log').read_text().strip()=='marble_kernel_import_crcs|modules=1393|kernel_imports=58501|crc_mismatches=0|fully_matched_kernel_imports=1393|imports_outside_vmlinux=0','CRC')
    check('hardware_names=138' in (second/'board-coverage.log').read_text(),'hardware IDs')
    check('kernel_seed=clean|patches=40|board_overlay=30|external_sources=302' in (d/'clean-19.log').read_text(),'initial inputs')
    quarantined=load(second/'quarantine.json')
    check(len(quarantined)==3444 and sum(n==0 for n in quarantined.values())==631 and
          (d/'relink-19.log').read_text().endswith('relink=pass\nresult=0\n'),'first interruption')
    state=(d/'halt/state.log').read_text().splitlines()
    check('No jobs running.' in state and 'empty_objects=122' in state and
          'empty_commands=177' in state and 'recipe=/var/tmp/marble-recipe.bMhXGZUH' in state,'source retry')
    check('The instance marble-hadk has shut down' in (d/'halt/stopped.log').read_text().splitlines()[-1],'builder state at capture')
    retry=(d.parent/'standalone-20261219/results/recipe-19.log').read_text().splitlines()
    check(retry[-1].startswith('stage=kernel|') and 'complete_tree_identical=1' not in retry,'incomplete build promoted')
    check('("'+ '/var/tmp/marble-kabi.PJh4cXte/obj")' in (source/'compdirs.log').read_text() and
          '("/var/tmp/marble-kabi.PJh4cXte/power-abi/obj")' in (source/'compdirs.log').read_text(),'debug paths')
    cfg=ref/'metadata/.config'
    check(sha(cfg)==expected['metadata/.config'],'Kconfig')
    settings=cfg.read_text()
    check(all('CONFIG_'+k+'=y' in settings for k in ('PM_AUTOSLEEP','PM_WAKELOCKS','MODVERSIONS','ARM64','NFS_V4')),'kernel settings')
    def warnings(file):return sorted(file.read_text().strip().split('\n\n'))
    diag=warnings(second/'board-check.log')
    check(diag==warnings(base/'board-check.log') and len(diag)==26,'checker messages')
    names=[re.match(r'WARNING: (CONFIG_\w+) is invalid',e).group(1) for e in diag]
    with (here.parent/'rebuild/config-notes.tsv').open() as stream:
        notes=list(csv.DictReader(stream,delimiter='\t'))
    check(sorted(names)==sorted(r['name'] for r in notes),'annotation coverage')
    records=load(d.parent/'filesystems-20261219/verified.json')
    check(records['network_filesystems']['NFS4.1']==2 and records['loopback_only'] and 'cuse' in records['registered_modules'],'FS scope')
    options=dict(re.findall(r'^(CONFIG_\w+)=(.+)$',settings,re.M))
    for row in notes:
        opt=row['name']
        row['value']=options.get(opt,'n' if '# '+opt+' is not set' in settings else '无对应已解析配置')
        if row['group']=='模块':check(row['value']=='m',opt)
        if opt=='CONFIG_NFS_V4_1':
            row['note']='该版本采用 NFS_V4。虚拟机已有两次 NFS 4.1 回环挂载和读写，缺手机跨设备验证。'
        if opt=='CONFIG_CUSE':
            row['note']='模块在虚拟机已加载。尚无真实应用端字符设备读写记录。'
    return dict(release='7.2.8-marble-hadk2',mode='archived-comparison-and-log-replay',
        counted_modules=len(allmods),identical=len(allmods)-len(changed),build_id_only=len(changed),
        image_bytes=59,notes=['vdso64','vdso32','image'],imports=58501,crc_mismatches=0,
        retested_from_first_interruption=True,quarantined_first_run=3444,
        second_run={'stage':'kernel','complete':False,'empty_objects':122,'empty_commands':177,'usable':False},
        full_rebuild_verified=False,hardware_tested=False,warning_groups=collections.Counter(r['group'] for r in notes),
        warnings=notes,release_accepted=False)
if __name__=='__main__':
    result=verify(Path(sys.argv[1]).resolve())
    print(json.dumps(result,indent=2,sort_keys=True,ensure_ascii=False))

