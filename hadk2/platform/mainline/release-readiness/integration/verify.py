#!/usr/bin/env python3
"""Replay the frozen 19 Dec integration evidence. No device connection."""
from pathlib import Path
import hashlib, json, re, runpy, sys, tarfile, gzip, struct
if not __debug__:sys.exit('Do not disable assertions')
here=Path(__file__).resolve().parent
root=Path(sys.argv[1]).resolve(); w=root.parent
k=w/'kernel-power-20261219';b=root/'board';h=w/'hybris-full-20261219';y=w/'boot-candidate-20261219'
v='7.2.8-marble-hadk2'
boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def digest(p):
    with p.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
def jo(p):return json.loads(p.read_text())
def checks(p,*expected):
    s=p.read_text()
    for text in expected:assert text in s,(p,text)
    return s
def matches(p,q):
    assert p.read_bytes()==q.read_bytes(),(p,q)
def verify_archive(base,filename,sha,n):
    f=base/filename
    assert digest(f)==sha
    with tarfile.open(f,'r:') as t:
        m=list(t)
        assert len(m)==len({x.name for x in m}) and all(x.isfile() for x in m)
        manifest=t.extractfile('SHA256SUMS').read().decode()
        entries={s[66:]:s[:64] for s in manifest.splitlines()}
        assert len(entries)==len(m)-1 and sum(x.endswith('.rpm') for x in entries)==n
        assert set(entries)|{'SHA256SUMS'}=={x.name for x in m}
        for name,record in entries.items():
            assert not Path(name).is_absolute() and '..' not in Path(name).parts
            assert hashlib.sha256(t.extractfile(name).read()).hexdigest()==record,name
        return entries
def packages():
    for a in ['records','runtime-abi','full-abi']:
        matches(h/('pkg01/'+a+'.json'),h/('pkg02/'+a+'.json'))
    matches(b/'final1/packages.json',b/'final2/packages.json')
    assert digest(b/'final1/packages.json')=='b640bc5114340355e73322389d2ccf6192a7716b96c3392dce3d9f76ca423b11'
    assert digest(h/'pkg01/records.json')=='8c7f31cac6add331abc0ad0275cf64d3ce2e349d29388e416379371f9386c305'
    entries=verify_archive(b,'private-trial.tar','183f1d739d46a4079b447377eb3cf6f55da0c144709c7081224ac866967aef3b',94)
    libs=verify_archive(h,'hybris-trial.tar','1a6da14fc3fe3757d2b01a533d312c2a4e4bcdd55b299cc251ed0aa4276150af',12)
    for name,record in libs.items():
        if name.endswith('.rpm'):assert entries['hybris/'+name]==record
    meta=jo(b/'final1/packages.json')
    assert len(meta)==41 and sum(x['paths'] for x in meta.values())==1011
    assert sum(x['scripts'] for x in meta.values())==41
    for name,r in meta.items():
        path=('base/' if name=='droid-config-halium-marble' else 'board/')+r['nevra']+'.rpm'
        assert entries[path]==r['sha256']==digest(b/'final1'/path)
        if path.startswith('board/'):assert 'kernel-uname-r('+v+')' in r['requires']
    assert meta['adaptation-marble-native-aw88263s']['nevra'].endswith('0.1-11.hadk2.2.aarch64')
    payload=jo(b/'payload.json')
    assert payload['guards']==45 and payload['removed_appledouble']==214
    assert payload['counts']=={'loose_modules':103,'module_references':150}
    assert [payload['nested'][n]['modules'] for n in ('typec','wlan')]==[11,13]
    checks(root/'rebuild.log','board_repeat=41|specs=41')
    for key,rec in jo(h/'pkg01/records.json').items():
        f='new/'+rec['nevra']+'.rpm'
        assert libs[f]==rec['sha256']==digest(h/'pkg01'/f)==digest(h/'pkg02'/f)
    kernel=next((k/'packaging').glob('*.rpm'))
    assert entries['kernel/'+kernel.name]==digest(kernel)=='601d799c0bccf9fb4cfa78767db156ac47217403b05aac33e9829b798de71167'
    report=jo(h/'pkg01/runtime-abi.json')
    assert len(report['files'])==21 and report['exports']==2582 and not report['import_holes']
    diff=[p for p,r in report['files'].items() if r['old']!=r['new']]
    assert diff==['usr/lib64/libhybris-platformcommon.so.1.0.0']
    for path,r in report['files'].items():
        assert not any(r[k] for k in ['changed','imports_gain','imports_loss','exports_gain','exports_loss','libs_loss'])
        assert r['libs_gain']==(['libgralloc.so.1'] if path in diff else [])
    assert sum(len(r['exports_loss']) for r in jo(h/'pkg01/full-abi.json')['files'].values())==6
    return dict(kernel=1,board=40,configuration=1,libhybris=6,archive_rpms_including_downgrades=94,hybris_elf_changed=1)
def physical():
    trial=checks(b/'full01.log',boot,'target_abi='+v,'packages=94|device_headers=795','production=simulation_only|upgrade=pass',
        'negative=missing-kernel-rejected','negative=early-kernel-removal-rejected','rollback=verified|headers=795',
        'clean_hybris=upgrade-and-downgrade-verified|packages=6','clean_board=verified|base_headers=754|rpm_install_verify_erase=42',
        'cleanup=0','scope=tmpfs-board-rpm|production_modified=0|boot_changed=0','phone_probe_exit=0')
    assert trial.count('rpm_verify=41|kernel_modules=1393|loose=103|legacy_links=0')==2
    assert trial.count('packages=6|verify=pass|new_graphics=1')==2
    assert trial.count('remove failed:')==trial.count('marble-halium-development.target.wants/')==8
    dyn=checks(h/'run01.log',boot,'negative=uncoordinated-upgrade-rejected','summary=fixed|ok=21|failed=0',
        'dispatch=pass|cycles=64','dims=64x64|stride=64|pixels=4096','dims=103x67|stride=128|pixels=6901',
        'rollback=verified|package_headers=795','missing=5','summary=rollback|ok=20|failed=1',
        'cleanup=0','scope=isolated-hybris-six-rpm|phone_install=0','phone_probe_exit=0')
    assert dyn.count('marble_adreno_pbuffer=ready|renderer=Adreno (TM) 730|rgba=255,64,128,255')==2
    assert dyn.count('|error|')==1
    assert digest(root/'installed.tsv')=='804a9d738832860dfb6db3977b3cb7e8a9a0b98e1af08c85d462b98cd4bfcbb1'
    checks(root/'check1-after.log','start='+boot,'end='+boot,'kernel=7.2.8\n',digest(root/'installed.tsv'),'active_services=8|temporary_dirs=0','watchdogs=0')
    checks(root/'check1-final.log','rpm_count=6','unexpected_restarts=0','failures=0')
    checks(root/'check1-next-start.log','activation_probe=complete|unmet=6','battery_temperature=i -9999','memory=s "unknown"')
    checks(root/'check1-probe-running-camera.log','camera_runtime=activation_pending')
    checks(root/'check1-probe-fingerprint-readiness.log','matching=0','enrollment=0')
    checks(root/'check1-probe-preserved-audio11.log','audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    live=checks(root/'check1-current.log',boot,'system_failed=0','slot=a','primary_crc32=pass|backup_crc32=pass',
                'remaining_staging_dirs=0','suspend_stats/success=0','bl_power=4','wlan0/operstate=up')
    assert live.count('/status=closed')==5
    return dict(boot=boot,kernel='7.2.8',installed=795,unmet_activation_checks=6,hybris_isolated=[21,21],
                hybris_stock=[20,21],rollback_checked=True,production_changes=False,audio_candidate=11,playback=False,recording=False)
def private_root():
    def lines(f):return set(f.read_text().splitlines())
    changed={}
    for op in ['prepare','install','undo','legacy','upgrade','downgrade']:
        s=checks(root/('lab5-'+op+'.log'),f'offline_operation={op}|root=lab5|result=0')
        assert 'scriptlet failed' not in s and 'error:' not in s
        if op in ('install','upgrade'):
            assert 'marble_display_defaults=verified|settings=5|scope=vendor-db' in s and 'integrated_install=pass' in s
            assert s.count('|enabled')==4 and 'ssu_mapping=timestamp-only|content=verified' in s
            assert (root/('lab5-'+op+'/candidate.verify')).read_text().strip()=='.......T.    /usr/share/ssu/board-mappings.d/10-marble.ini'
            assert (root/('lab5-'+op+'/config.verify')).read_text()==''
    matches(root/'lab5-upgrade/installed.tsv',root/'lab5-install/installed.tsv')
    matches(root/'lab6-install/installed.tsv',root/'lab5-install/installed.tsv')
    expected={s.replace('defaultuser|','vendor|') for s in lines(root/'display.log') if s.startswith('defaultuser|')}
    assert len(expected)==5 and expected==lines(root/'lab5-upgrade/defaults')==lines(root/'lab5-install/defaults')
    for pre,post,total,tsv in [('prepare','undo',23406,'prepared'),('legacy','downgrade',25866,'legacy')]:
        before=root/('lab5-'+pre);after=root/('lab5-'+post)
        checks(root/('lab5-'+post+'.log'),'system_defaults_and_ldconfig=identical','scoped_snapshot=identical')
        for a in ['snapshot.json','semantic.sha256']:matches(before/a,after/a)
        matches(before/(tsv+'.tsv'),after/'returned.tsv')
        assert len(jo(before/'snapshot.json'))==total
        raw=jo(after/'raw.json');end=jo(after/'snapshot.json')
        assert raw.keys()==end.keys()
        fixes=sorted(k for k in raw if raw[k]!=end[k])
        assert fixes==jo(after/'changes.json')==['/etc/dconf/db/vendor-variant','/var/cache/ldconfig/aux-cache']
        changed[post]=dict(paths=total,rpm_headers=len(lines(after/'returned.tsv')),cache_restores=fixes)
    a=lines(root/'installed.tsv');b0=lines(root/'lab5-install/installed.tsv')
    assert len(a)==len(b0)==795 and len(a&b0)==747
    extras=jo(root/'extra.json')
    assert len(extras)==32 and [p for p,r in extras.items() if r['header']!=r['observed']]==['jolla-developer-mode-0.6.25-1.5.16.jolla.aarch64.rpm']
    for name,entry in extras.items():assert digest(root/'extra'/name)==entry['sha256'],name
    assert (root/'lab5-prepare/signatures').read_text().count('Header V3 RSA/SHA256 Signature, key ID 47394f23: NOKEY')==31
    return dict(transaction=47,installed_headers=795,identical_to_current=747,rollback=changed,missing_signature_keys=31)
def kernel():
    tree=k/'release-tree'
    hashes=runpy.run_path(str(here.parent/'kernel/rebuild/read-transfer.py'))['verify'](k)
    cov=jo(tree/'coverage.json')
    assert len(hashes)==1416 and cov['release']==v and cov['covered']==138 and len(cov['by_name'])==1393
    for rec in cov['by_name'].values():assert hashes['lib/modules/'+v+'/'+rec['path']]==rec['sha256']
    assert not (k/'depmod-crc.log').read_bytes() and not (k/'depmod-system.log').read_bytes()
    checks(k/'board-crcs.log','modules=1393|kernel_imports=58501|crc_mismatches=0|fully_matched_kernel_imports=1393|imports_outside_vmlinux=0')
    checks(k/'build.log','power_build_result=0')
    checks(k/'image-compat.log','ready|checks=25|scope=config-only')
    checker=(k/'board-check.log').read_text()
    assert 'ERROR:' not in checker and checker.count('WARNING:')==26
    old=jo(k/'guest-control.json');new=jo(k/'guest-power.json')
    assert old['loaded']==new['loaded']==20 and old['order']==new['order']
    assert old['mce']=='mce_backend=none|missing=3' and 'timed_lock=expired|suspends=0' in new['mce']
    for q in ('control','power'):
        s=checks(k/f'guest-{q}.log','qemu_exit=0','old_evdev=refused','altered_crc_evdev=refused','modules_verified=19')
        assert jo(k/f'guest-{q}.json')['mce'] in s
    return dict(kernel=v,modules=1393,crc=58501,mer_errors=0,mer_warnings=26,power_backend='QEMU: autosleep and timed locks',phone_suspend=False)
def transport():
    source=runpy.run_path(str(here.parent/'kernel/transport/capsule.py'))
    a=y/'candidate';z=y/'repeat'
    report=jo(a/'report.json')
    for p in ('offline-only.boot.bin','offline-only.fit.bin','report.json'):matches(a/p,z/p)
    image=(a/'offline-only.boot.bin').read_bytes();fit=(a/'offline-only.fit.bin').read_bytes()
    assert source['sha'](image)==report['boot']=='83eb181fb374e50644f5265cf373c21bb6febb3ada6e288153685b9916241292'
    assert source['sha'](fit)==report['fit']=='a3331646c4b2bbe3554dbeed1ac93c1d0bffa8a70576ae17ab9cabd4ed94ede6'
    loader,dt=source['decode'](image)
    source['layout'](loader,fit,image)
    props=source['pair']['properties'](fit)
    for n in ('kernel','ramdisk','fdt'):
        key='/images/'+n+'/'
        assert hashlib.sha256(props[key+'data']).digest()==bytes(props[key+'hash-1/value'])
    assert gzip.decompress(props['/images/kernel/data'])==(k/'release-tree/metadata/Image').read_bytes()
    assert report['other_records']==141 and report['early_modules']==19 and report['unchanged_dt']==4518
    assert len(report['adc_properties'])==12
    lab=jo(y/'test01/summary.json')
    assert lab['image']==digest(k/'release-tree/metadata/Image') and lab['ramdisk']==source['sha'](props['/images/ramdisk/data'])
    assert lab['fs']==digest(y/'lab6-qemu.ext4')
    checks(y/'test01/guard.log','marble-lvm2: userdata-partname-mismatch')
    checks(y/'test01/setup.log','fixture_created=pass','fixture_result=0')
    for run in (0,1):
        checks(y/f'test01/boot-{run}.log','guest_assert_rc=0','pid1=systemd|sfos=5.3.0.26','integrated_qemu=verified|packages=795|kernel_modules=1393')
    return lab
if __name__=='__main__':
    print(json.dumps(dict(physical=physical(),packages=packages(),kernel=kernel(),root=private_root(),boot=transport(),
                          production_rollback_tested=False,release_accepted=False),sort_keys=True,indent=2))
