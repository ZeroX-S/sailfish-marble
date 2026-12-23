"""Bind the unbooted tree, source RPM manifest, actual RAM install, cleanup, and independent readback.
Quick replay checks the small evidence and does not claim a fresh 2 GiB rehash.
"""
from pathlib import Path
import os,sys,json,re
from compression import zstd
from audit import evaluated,BOOT
from cache_inputs import retirement,scope
from combine import NAME,sha,need,encode

PINS={
    'verified1.json':'9862f16f06aead551dbb08f5a1f44ef3d97b73bf50277adc1d1abf1d563b95e4',
    'audit.json':'efa3eef53aec30f8697e3f4d771bb514c0ccdf435ad573999d44b2ca756e5384',
    'layout.json':'909b99859da0a680053082d8f897d85df2d2a003c079705ab86575bfe2ac6feb',
    'intact.log':'59921d9d2f78406bf641ca0bcd8e54045b4b972ca58ec1925fad2540ba878b35',
    'retired.log':'bf6a6b7bd83688cbaccef09a60dc24f5007f086204ae1336cbc8f661fa097b7b',
    'root1/report.json':'ed2446980e0868988bada14e2108a3cff780abe015c64aa370075189b26ceced'}
def get(t,name):
    f=t/name
    need(f.is_file() and f.resolve()==f and f.stat().st_size<16000000 and f.stat().st_mode&0o077==0,name)
    raw=f.read_bytes()
    if name in PINS:need(sha(raw)==PINS[name],name)
    return raw
def root(t):
    archive=t/'root1'/NAME
    info=json.loads(get(t,'root1/report.json'))
    need(archive.resolve()==archive and archive.is_file() and archive.stat().st_nlink==1 and
        archive.stat().st_size==info['archive_bytes'] and archive.stat().st_mode&0o077==0,'private root archive')
    manifest=get(t,'root1/entries.json.zst')
    members=zstd.decompress(manifest)
    need(sha(members)==info['manifest_sha256'],'metadata')
    return info,json.loads(members)
def verify(d):
    t=scope(d)
    actual=json.loads(get(t,'audit.json'))
    need(evaluated(d,'case2')==actual and json.loads(get(t,'layout.json'))==actual['root'],'RAM evidence')
    need(get(t,'retire.sh').decode()==retirement(d),'release scope')
    clear=get(t,'retired.log').decode().splitlines()
    need(clear.count('cache_released=1|input='+actual['cache']+'|rpm_files=795')==1 and
         'boot_end='+BOOT in clear and 'temporary=absent|mounts=absent|trial_root=absent|production_policy=absent' in clear and
         clear[-1]=='production_root=unchanged|temporary_mounts=0|candidate_installed=0','cached input residue')
    need(get(t,'intact.log')==get(d,'finish-device.log'),'device pre/post state')
    need(sha(get(d,'engineering.sha256'))=='707b1ebe7198a86883963f85dd2601d8386c47d358511eb62a3d6628218d7757','base manifest')
    need(sha(get(d,'delivery-full.json'))=='de3c4ec444fec6afb74004e17f7ff9ebbdc04e3363de91b4447a25baed1ae708','base materials')
    info,members=root(t)
    confirm=json.loads(get(t,'verified1.json'))
    need(get(t,'combined1.json')==get(t,'root1/report.json'),'archive receipt')
    need(confirm['archive']==info['sha256'] and confirm['selection']==info['selection']=='case2' and
         confirm['types']==info['payloads'] and confirm['attributes']==info['annotation_count']==7861 and
         sum(confirm['payload_bytes'].values())==info['payload_bytes'] and
         len(members)==info['entries']==confirm['paths']==37236,'tree content')
    need(all(info['source'][key]==value for key,value in actual['root'].items()),'capture identity')
    need(not any(confirm[key] for key in ['physical_boot','physical_install','release_accepted']) and
         not any(info[key] for key in ['authorized_for_install','physical_boot','rollback_on_device','release_ready']),'scope')
    for path in ['/etc/hostname','/var/lib/systemd/random-seed','/var/lib/dbus/machine-id','/etc/marble-trial9']:
        need(path not in members,path)
    need(members['/etc/machine-id']['size']==0 and
        all(not path.startswith('/home/') or path=='/home/appsupport-root' for path in members),'initial state')
    batch={k:sha(get(t,k)) for k in sorted([*PINS,'root1/entries.json.zst','case2/filtered.log','case2/changes.gz',
          'case2/installed.tsv','case2/known','case2/SHA256SUMS','case2/combined.sh','case2/invoke.sh','case2/isolate.sh',
          'input2/inputs.sha256','input2/transfer.json','input2/run.log','tool2/build.log','tool2/snapshot','retire.sh'])}
    batch['root1/'+NAME]=confirm['archive']
    need(sha(get(t,'case2/filtered.log'))==actual['hash'],'filtered witness')
    batch={**batch,'../engineering.sha256':sha(get(d,'engineering.sha256')),'../delivery-full.json':sha(get(d,'delivery-full.json'))}
    proof=''.join(v+'  '+k+'\n' for k,v in sorted(batch.items())).encode()
    return proof,dict(boot=BOOT,rpm_inputs=795,headers=actual['install']['installed_total'],unchanged_live_headers=799,
        cached_packages_retired=795,tree=confirm,source_manifest=sha(get(d,'engineering.sha256')),files_bound=len(batch),
        local_index=sha(proof),unresolved_rpm_rows=actual['rpm_verify_deltas'],quick_check_rehashes_archive=False,
        hardware_tested=False,release_accepted=False,physical_rollback=False)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(sys.argv[2:] in (['--create'],['--check']),'usage')
    proof,result=verify(d)
    if sys.argv[2]=='--create':
        with (scope(d)/'root.sha256').open('xb') as out:out.write(proof)
    else:need(get(scope(d),'root.sha256')==proof,'root manifest')
    print(encode(result).decode(),end='')
