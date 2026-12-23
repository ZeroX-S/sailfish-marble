#!/usr/bin/env python3
"""Replay the graph of device, RPM, rootfs and kernel evidence after PSI v2."""
import runpy,sys,re,json
from pathlib import Path
if not __debug__:sys.exit('assertions required')
d=Path(sys.argv[1]).resolve()
here=Path(__file__).resolve().parent
api=runpy.run_path(str(here/'verify.py'))
digest,checks,jo,matches,archive=[api[k] for k in ('digest','checks','jo','matches','verify_archive')]
m=d/'monitor';h=api['h'];virt=api['y']/'revision2'
old=jo(d/'initial-verified.json')
assert not old['release_accepted']
pm=runpy.run_path(str(here/'monitor/verify.py'))['prove'](d)
assert pm==jo(m/'verified.json')
checks(d/'post-after.log',digest(d/'current.tsv'),'active_services=8|temporary_dirs=0','watchdogs=0')
checks(d/'post-current.log','system_failed=0','successful=1','primary_crc32=pass|backup_crc32=pass','remaining_staging_dirs=0')
checks(d/'post-final.log','rpm_count=6','unexpected_restarts=0','failures=0')
checks(d/'post-probe-running-camera.log','camera_runtime=activation_pending')
checks(d/'post-probe-fingerprint-readiness.log','template_enumeration=0|enrollment=0|matching=0')
s=checks(m/'refreshed.log',api['boot'],'production=simulation_only|upgrade=pass','packages=94|device_headers=795',
        'rollback=verified|headers=795','clean_hybris=upgrade-and-downgrade-verified|packages=6',
        'clean_board=verified|base_headers=754|rpm_install_verify_erase=42','cleanup=0','phone_probe_exit=0')
assert s.count('rpm_verify=41|kernel_modules=1393|loose=103')==2 and s.count('remove failed:')==8
assert s.count('negative=')==2 and 'sailfish_test=ready' in s
trial=archive(m,'private-trial.tar','e73fea4965c7642ebd4d821c9fb713e9c58c7123909bd90c517050b01f624bb3',94)
for sub,version in [('old','2'),('board','2.hadk2.3')]:
    name='adaptation-marble-mce-memory-0.1-'+version+'.aarch64.rpm'
    assert trial[sub+'/'+name]==digest(m/name)
s=checks(h/'run02.log',api['boot'],'negative=uncoordinated-upgrade-rejected','subdriver_rpm=verified','summary=fixed|ok=21|failed=0',
         'dispatch=pass|cycles=64','pixels=4096|releases=2','pixels=6901|releases=2','egl_path=fixed|stderr_lines=0',
         'egl_path=rollback|stderr_lines=1','rollback=verified|package_headers=795','summary=rollback|ok=20|failed=1',
         'cleanup=0','sailfish_test=ready','phone_probe_exit=0')
assert s.count('library "eglSubDriverAndroid.so" not found')==1
assert s.count('marble_adreno_pbuffer=ready|renderer=Adreno (TM) 730|rgba=255,64,128,255')==2
s=checks(h/'subdriver01.log','original_warning_reproduced=1','cleanup=0','phone_probe_exit=0')
assert s.count('|search_path=default|stderr=empty')==3
addon=archive(h,'hybris-with-egl.tar','3cdf10dd3ff4615d4e0648012de816fae0fe1cf48de9592699128a80933eb33d',13)
link=next((h/'egl1').glob('*.rpm'))
assert addon['path/'+link.name]==digest(link)==digest(h/'egl2'/link.name)
for op in ['prepare','install','undo','legacy','upgrade','downgrade']:
    s=checks(m/('lab7-'+op+'.log'),f'offline_operation={op}|root=lab7|result=0')
    assert 'scriptlet failed' not in s and 'error:' not in s
    if op in ('install','upgrade'):
        assert 'marble_display_defaults=verified|settings=5' in s and 'integrated_install=pass|upgrade=47' in s
        matches(d/'lab5-install/defaults',m/('lab7-'+op+'/defaults'))
        matches(d/'lab5-install/candidate.verify',m/('lab7-'+op+'/candidate.verify'))
        assert not (m/('lab7-'+op+'/config.verify')).read_text()
matches(m/'lab7-install/installed.tsv',m/'lab7-upgrade/installed.tsv')
matches(m/'lab7-install/installed.tsv',m/'lab8-install/installed.tsv')
inventory=m/'lab8-install/installed.tsv'
assert digest(inventory)=='a4b214c4a239edb851f4f801882c1a726bd23ccfa113ba8f16b378602d3745e7'
assert len(set(inventory.read_text().splitlines())&set((d/'current.tsv').read_text().splitlines()))==747
paths={}
for a,z,name,count in [('prepare','undo','prepared',754),('legacy','downgrade','legacy',794)]:
    pre=m/('lab7-'+a);post=m/('lab7-'+z)
    checks(m/('lab7-'+z+'.log'),'system_defaults_and_ldconfig=identical','scoped_snapshot=identical')
    matches(pre/(name+'.tsv'),post/'returned.tsv')
    assert len((post/'returned.tsv').read_text().splitlines())==count
    matches(pre/'semantic.sha256',post/'semantic.sha256')
    matches(pre/'snapshot.json',post/'snapshot.json')
    raw,snap=jo(post/'raw.json'),jo(pre/'snapshot.json')
    assert raw.keys()==snap.keys() and len(raw)==old['root']['rollback'][z]['paths']
    assert sorted(k for k in raw if raw[k]!=snap[k])==jo(post/'changes.json')==old['root']['rollback'][z]['cache_restores']
    paths[z]=len(snap)
q=jo(virt/'r3/summary.json')
assert q['image']==old['boot']['image'] and q['ramdisk']==old['boot']['ramdisk']
assert q['fs']==digest(virt/'lab8-qemu.ext4')
assert q['monitors']==2 and q['mce_memory']=='normal' and q['boots']==2
assert not q['phone_boot'] and not q['bootloader_executed']
checks(virt/'r3/guard.log','marble-lvm2: userdata-partname-mismatch')
for i in (0,1):
    checks(virt/f'r3/boot-{i}.log','guest_assert_rc=0','pid1=systemd|sfos=5.3.0.26',"qemu_memory=('normal',)|fd_count=2",
           'integrated_qemu=verified|packages=795|kernel_modules=1393')
print(json.dumps(dict(kernel=old['kernel'],physical={**old['physical'],'production_changes':['adaptation-marble-mce-memory-0.1-2.aarch64']},
                      monitor=pm,root=old['root'],packages=old['packages'],boot=q,egl_link_in_separate_test=True,
                      production_rollback_tested=False,release_accepted=False),indent=2,sort_keys=True))
