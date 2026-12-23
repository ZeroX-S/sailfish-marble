#!/usr/bin/env python3
"""Correlate the measured trees, source, reversible repair and archive records."""
import hashlib,json,sys,os,re,runpy,base64
from pathlib import Path
from reference import TAGS,TALLY,need,sha,pin,table
from collections import Counter
src=Path(__file__).resolve().parent
trans=runpy.run_path(str(src/'run-replica.py'))
bundle=runpy.run_path(str(src/'donor-package.py'))
def one(text,p):
    value,=re.findall('^'+p+'$',text,re.M)
    return value
def verify(d):
    partinfo=bundle['inputs'](d)
    source=d/'source2'
    archive=json.loads((d/'donor/readback.json').read_text())
    manifest=json.loads(pin(source/'report.json',bundle['REF']))
    need(manifest['mode']=='stopped-vm-read-only' and not manifest['vm_started'],'stopped VM')
    recorded=pin(d.parent/'standalone-20261219/extract3.log','c698b475be5361f48e1416c8e10499d723bc0583f3b26478a981ff3f8a0fe93f').decode()
    need(all(h+'  '+k in recorded.splitlines() for k,h in manifest['manifests'].items()),'source derivation')
    sample=pin(d/'verify-source-20261220-045355.log',bundle['PHONE']).decode()
    view=pin(d/'base-meta-20261220-045546.log',bundle['META']).decode()
    code=pin(d/'replica1/replica',trans['BIN'])
    build=pin(d/'replica1/build.log','dfdf5fd039a40081f5af220f31892bb0287dc466530fdc0ce0fc5d0437e3b44a').decode()
    need(sha((src/'replica.c').read_bytes())+'  source/replica.c' in (d/'replica1/inputs.sha256').read_text().splitlines() and
        build.count(sha(code)+'  replica\n')==2 and 'build=single|cpu=0|jobs=1|caps=0|vmem_kib=170000' in build and
        'private_build_cleaned=yes|rc=0' in build and build.endswith('exit=0\n'),'native witness')
    trial=pin(d/'attributes1/run.log','4ae63800689ce3374a1aa6f78ef32e52ba9a14114e6115ad1b5f348c9125ff99').decode()
    need(trial.endswith('phone_exit=0\n') and 'replica_refused=' not in trial and (d/'attributes1/run.sh').read_text()==trans['recipe'](),'metadata transaction')
    root_records=[]
    for text in (sample,view,trial):
        for key in ('boot=717ffe79-92d6-44ea-80ed-e52a7fd3abc7|android=1445|tick=1426',
            'mount=226|source=/usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc|target=vendor/etc/init/vndservicemanager.rc|type=ext4|opts=rw,noatime',
            'base_rc=d850ff8c245716368f78de579b60dfa49b4b451ed611ed104a66cdd3a04c2b9f|id=64512:747160',
            'screen=4|failed=0','temporary=removed|live_mounts=unchanged|active_policy=absent'):
            need(text.splitlines().count(key)==1,key)
        need(text.count('|id=64512:615159|digest=71053a59906dfd3a71613e29173134573a96e2b800876bb788ea82a7cfa74110')==3,'overlay confused with source')
        root_records.append(one(text,r'volume=/\|block=4096\|free=(\d+)\|free_nodes=(\d+)\|type=ext2/ext3'))
    need(len(set(root_records))==1,'space window')
    sizes=0;details=[]
    for tag in TAGS:
        records=partinfo[tag]
        files,entries,attrs=TALLY[tag]
        count=Counter(v['type'] for v in records.values())
        changes=sum(v['group_changed'] for v in records.values())
        kt,size=one(trial,'donor='+tag+r'\|kib=(\d+)\|entries='+str(entries)+r'\|links='+str(count['l'])+
               r'\|special=0\|readonly=1\|nested=0\|files='+str(files)+r'\|unique='+str(files)+r'\|logical=(\d+)\|sectors=\d+\|multi_linked=0')
        sizes+=int(kt)*1024
        model='replica='+tag+f'|entries={entries}|links={count["l"]}|files={files}|contents=empty|attrs=0|labels=0|caps=0|other=0|unsupported=0'
        need(model in trial.splitlines() and trial.count('operation=adjust|part='+tag+'|links='+str(changes)+'\n')==1 and
             trial.count('operation=undo|part='+tag+'|links='+str(changes)+'\n')==1 and
             trial.count('reverted='+tag+'|identical=1|source_changed=0|bytes_copied=0\n')==1,'metadata round trip')
        raw=one(sample,'meta='+tag+r'\|sha=([0-9a-f]{64})\|count='+str(entries))
        expected=manifest['manifests'][tag+'.copy.meta']
        need(('adjusted='+tag+'|from='+raw+'|to='+expected) in trial.splitlines(),'reference metadata')
        info=json.loads((d/'donor'/tag/'report.json').read_text())
        result,=[item for item in archive['parts'] if item['partition']==tag]
        path=d/'donor'/tag/'tree.tar.zst'
        need(path.is_file() and not path.is_symlink() and path.stat().st_mode&0o077==0 and
           result['archive_bytes']==info['compressed']==path.stat().st_size and result['archive_sha256']==info['sha256'],'archive')
        need(result['all_fields_match'] and result['restored_groups']==changes and
           result['bytes']==int(size) and result['attrs']==attrs==sum(len(v['xattrs']) for v in records.values()),'package fidelity')
        need(count==result['objects'] and count['f']==files and entries==sum(count.values()),'object count')
        need(sum(x['mode_normalized'] for x in records.values())==count['l'],'kernel link modes')
        details.append(dict(part=tag,source_manifest=manifest['manifests'][tag+'.sha256'],archive_sha=info['sha256'],group_changes=changes,
            source_metadata=expected,phone_metadata=raw,logical_bytes=int(size),allocated_kib=int(kt),entries=entries,files=files,
            xattrs=attrs,selinux=entries,file_caps=attrs-entries))
    need([archive[k] for k in ('files','attrs','entries','restored_groups')]==[6700,7858,7846,403] and
       not archive['extraction_proven'] and not archive['installed_on_phone'],'no installation claim')
    free=4096*int(root_records[0][0])
    peak=max(json.loads((d/(f+'.json')).read_text())['tests'][0]['peak_tmpfs_kib'] for f in ['clean10','jobs10','switch10'])
    return dict(boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7',trees=details,files=6700,metadata_entries=7846,symlinks=657,
        mobile_visible_xattrs=0,reference_selinux=7846,reference_file_caps=12,archive_extattrs=7858,
        source_content_match=True,live_metadata_match=False,symlink_groups_restored_in_tmpfs=403,
        nested_mounts_excluded=1,stage_partition_bytes=sizes,root_free_bytes=free,root_free_inodes=int(root_records[0][1]),
        ram_trial_peak_kib=peak,arithmetic_remainder_bytes=free-sizes-peak*1024,
        installation_capacity_proven=False,userspace_extracted_on_target=False,arm64_booted_candidate=False,
        production_changes=False,release_approved=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
