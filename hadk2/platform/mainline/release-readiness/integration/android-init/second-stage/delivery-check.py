#!/usr/bin/env python3
"""Reconcile the v10 release inputs, engineering image and phone state. No device operations."""
import json,sys,os,hashlib,re,time,runpy
from pathlib import Path
from reference import pin,need,sha,TAGS,TALLY
src=Path(__file__).resolve().parent
READBACK='7904cfca5812618b8ed70d50516948e84d0018c4367ae20600963bddc0a8b300'
OBSERVED='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def exact(txt,*values):
    for line in values:need(txt.splitlines().count(line)==1,line)
def profile(d,key):
    return json.loads((d/key).read_text())
def continuity(d):
    end=pin(d/'finish-device.log','59921d9d2f78406bf641ca0bcd8e54045b4b972ca58ec1925fad2540ba878b35').decode()
    exact(end,'boot='+OBSERVED+'|os=5.3.0.26|kernel=7.2.8|board=marble','end='+OBSERVED,
          'temporary_paths=0|temporary_mounts=0|candidate_installed=0|screen=4|failed=0',
          'digest=54d65b6a3caea6884d966c989b9713c8ba9f5d3db40b0644467c538a0f2029a3','headers=799',
          'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607',
          'android=1445|ticks=1426|state=RUNNING',
          '/run/marble-halium/android.conf: OK','/usr/libexec/marble-official/start-android: OK',
          '/proc/1445/root/vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so: OK')
    need(end.count('.ko: OK\n')==6 and end.count('|restarts=0\n')==7,'live state')
    identity=set(re.findall(r'^process=[\w-]+\|pid=\d+\|start=\d+$',end,re.M))
    need(len(identity)==8,'final identity')
    for k in ('case2','case3','case4','cap2','cap3'):
        txt=(d/k/'run.log').read_text()
        samples=re.findall(r'^process=[\w-]+\|pid=\d+\|start=\d+$',txt,re.M)
        need(len(samples)==14 and set(samples)<=identity and samples[:7]==samples[7:],'process or timestamp changed')
    need('trial=absent|reason=wrong-kernel-or-root' in (d/'current-profile.log').read_text(),'unexpected profile')
    return dict(boot=OBSERVED,unchanged_processes=len(identity),no_service_restarts=7,live_rpm_headers=799,live_kernel='7.2.8',
                audio_candidate=11,modules=6,cleanup=True,panel=4,physical_reboot=False)
def ext4(d):
    witnesses=json.loads(pin(d/'donor/readback.json',READBACK))
    mobile=profile(d,'donor.json')
    need(mobile['boot']==OBSERVED and not mobile['installation_capacity_proven'],'phone')
    checks=[]
    proof={'system':'1e575344e67acc1f41283b6dc737bd29d41a46aa4a5d859ef54a9142d8d8f66a',
           'odm':'adbdb0341957ab585ef470761cfefa1856ac98e1fcee9b38fda4cb34618e8b27',
           'vendor':'89c560e2c625b21afc5a8d18bfdfa909e3314afb2cf9f0048b54e73cf2bd84d2'}
    for n in TAGS:
        record=json.loads(pin(d/f'ext4-{n}.json',proof[n]))
        prior,=[x for x in witnesses['parts'] if x['partition']==n]
        need(record['source']==prior['archive_sha256'] and record['partition']==n and record['fsck_exit']==0 and record['fsck_passes']==5,'filesystem check')
        need((record['files'],record['entries'],record['xattrs'])==TALLY[n] and record['stamp_checks']==record['entries'] and
             record['written_and_read']==prior['bytes'] and record['object_modes']=='exact','file or metadata')
        need(record['fast_symlinks']+record['block_symlinks']==prior['objects'].get('l',0),'targets')
        need(record['new_file_removed'] and not record['device_changed'] and not record['phone_io'] and not record['physical_install_accepted'],'scope')
        need(record['added_ext4_bytes']%4096==0 and record['added_ext4_bytes']>0,'allocation')
        checks.append(record)
    need(not list(d.glob('.restore-*')),'temporary image')
    return dict(partitions=checks,allocated_delta=sum(x['added_ext4_bytes'] for x in checks),
                verified_bytes=sum(x['written_and_read'] for x in checks),entries=sum(x['entries'] for x in checks),
                xattrs=sum(x['xattrs'] for x in checks),phone_filesystem_tested=False)
def digest(path,bulk):
    need(not path.is_symlink() and path.stat().st_nlink==1 and path.is_file(),'regular files')
    h=hashlib.sha256()
    with path.open('rb') as f:
        while data:=f.read(524288):
            h.update(data)
            if bulk:time.sleep(len(data)/16/1024/1024)
    return h.hexdigest()
def confirm(d,full):
    need(d.name=='halium-loops-20261219' and d.stat().st_mode&0o077==0,'private workspace')
    report=profile(d,'summary.json')
    state=continuity(d)
    storage=ext4(d)
    release=d/'release10'
    index=profile(release,'inventory.json')
    items=index['assembly']
    need(len(items)==795 and len({r['name'] for r in items})==795,'membership')
    pkg={r['name']:r for r in items}
    need(pkg['adaptation-marble-native-aw88263s']['release']=='11.hadk2.2' and
         pkg['adaptation-marble-init-policy']['sha256']==report['package'] and
         pkg['kernel-adaptation-halium-marble-hadk2']['version']=='7.2.8' and
         sum(r['name'].startswith('libhybris') for r in items)==6,'bill of materials')
    need(len({x['sha256'] for x in items})==795,'unique inputs')
    for r in items:
        p=d.parent/r['relative']
        need(p.resolve()==p and p.is_relative_to(d.parent) and p.stat().st_size==r['bytes'],'source')
        if full:need(digest(p,True)==r['sha256'],'package content')
    scope=profile(d,'first-image.json')
    need(scope['exact_reverse'] and scope['builds']==2 and not scope['signed'] and not scope['trial_boot'],'scope')
    record=scope['first_start'];rt=record['transport']
    need(rt['transport_sha']==report['paired_ram'] and rt['fit_bytes']==33557032,'RAM pair')
    archive=json.loads(pin(d/'donor/readback.json',READBACK))
    direct={f"donor/{p['partition']}/tree.tar.zst":p['archive_sha256'] for p in archive['parts']}
    direct.update({'ram1/offline-only.usb.bin':rt['transport_sha'],'ram1/offline-only.fit.bin':rt['fit_sha'],
                 'first10/storage-init':record['init'],'pack1/policy.rpm':report['package']})
    for name,h in direct.items():
        p=d/name
        need(p.is_file() and not p.is_symlink() and p.stat().st_mode&0o077==0,name)
        if full:need(digest(p,True)==h,name)
    for path in ['control10/mobile.sha256','control10/manifest.json','first10/trial-witness.sh','first10/job-reader.sh',
                  'first-gate.json','first-image.json','donor/readback.json','donor.json','summary.json','finish-device.log',
                  'current-profile.log','clean10.json','jobs10.json','switch10.json','transaction.json']:
        direct[path]=digest(d/path,False)
    for n in TAGS:
        for name in (f'ext4-{n}.json',f'donor/{n}/mtimes.json',f'donor/{n}/report.json'):
            direct[name]=digest(d/name,False)
    for p in sorted(release.iterdir()):
        if p.is_file():direct[str(p.relative_to(d))]=digest(p,False)
    for line in (release/'index.sha256').read_text().splitlines():
        h,k=line.split('  ');need(direct['release10/'+k]==h,k)
    need(direct['first10/trial-witness.sh']==profile(d,'first-gate.json')['witness_sha'],'collector')
    need(direct['first10/job-reader.sh']==profile(d,'first-gate.json')['jobs_reader_sha'],'job reader')
    need(report['production']['ready']==False and not report['release_approved'],'runtime scope')
    manifest=''.join(h+'  '+k+'\n' for k,h in sorted(direct.items()))
    return manifest,dict(scope='local private input set',device=state,ext4=storage,software_input_count=795,
        hardware_components=49,archive_sha256=sha(manifest.encode()),archive_components=len(direct),
        all_payloads_rehashed=full,post_install_triggered=True,first_boot_tests=2,policy_versions=report['direct_upgrade'],
        booted_candidate=False,production_rollback_validated=False,release_accepted=False)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(sys.argv[2:] in (['--full'],['--check'],['--create']),'action')
    full=sys.argv[2]=='--full'
    manifest,report=confirm(d,full)
    output=d/'engineering.sha256'
    if sys.argv[2]=='--create':
        with output.open('x') as f:f.write(manifest)
    else:need(output.read_text()==manifest,'manifest entries')
    print(json.dumps(report,indent=2,sort_keys=True))
