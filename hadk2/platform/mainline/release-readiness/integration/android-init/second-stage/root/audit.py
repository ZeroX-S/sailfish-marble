"""Offline check of a new private installation, export and rollback."""
import sys,os,runpy,re,json,hashlib,gzip
from pathlib import Path
from capture import here,scope,checked,sha,build_inputs,label,BATCH,checksum
from layout_data import unique,need,actual,BOOT
from set10 import LAST
checks=runpy.run_path(str(here.parent/'verify-full.py'))
def evaluated(d,key):
    t=scope(d);directory=t/key
    cfg,data=build_inputs(d)
    need((directory/'invoke.sh').read_text()==cfg,'run invocation')
    for name in ('isolate.sh','combined.sh','known','SHA256SUMS','installed.tsv','after.sha256'):
        need((directory/name).read_bytes()==data[name],name)
    record=(directory/'filtered.log').read_text()
    receipt=(t/BATCH/'run.log').read_text()
    transfer=json.loads((t/BATCH/'transfer.json').read_text())
    need(transfer['sha256']=='c947a02367a06c59ca410ca903c073a7fe6ee6d9ceb70dd544352d93c40aaf9e' and
         transfer['rpm_sha256_checks']==795 and transfer['total']/transfer['elapsed']<transfer['limit']==1048576,'upload')
    need(checks['stable'](record)==checks['stable'](receipt),'live restart')
    delta=checked(d.parent/'standalone-20261219/results/standalone/root3-report/all.verify','dac511751f1c4b982652dd4c1bc1de3aa815dea2ebff308767175cef04b7b74d')
    active=checks['application'](record,data,delta)
    checks['LEGACY']['storage_result'](record)
    who=checks['actual_mounts'](record)
    need(active['run'].endswith('.'+who),'lxc identity')
    trip=checks['LEGACY']['roundtrip'](record,data)
    checks['exact'](record,'profile_export=private|read_only=1|nested=0|credentials=unconfigured|machine_id=empty|users=0',
        'capture_begin='+active['run'],'capture_end='+active['run'],'snapshot_cleanup=1|retained_target=unchanged')
    expected,digest=unique(record,r'capture_bytes=(\d+)\|hash=(\w+)')
    h=hashlib.sha256()
    with gzip.open(directory/'changes.gz','rb') as inp:
        while part:=inp.read(262144):h.update(part)
        need(h.hexdigest()==digest and inp.tell()==int(expected),'response identity')
    entries,extra,info=actual(d,key)
    need(record.index('guard=accepted')<record.index('profile_export=')<record.index('snapshot_cleanup')<
         record.index('source_count=217')<record.index('lxc_exit=0')<record.index('root_roundtrip=verified'),'unbooted capture order')
    need(active['installed_total']==797 and active['headers_sha']==sha((d/'release10/installed.tsv').read_bytes()),'header check')
    return dict(boot=BOOT,install=active,transaction=trip,root=info,case=key,cache=label(d),
         stable_processes=7,rpm_verify_deltas=40,host_changes=False,physical_boot=False,release_accepted=False,
         hash=sha(record.encode()),known_contents=len(data['known'].splitlines()))
if __name__=='__main__':
    os.umask(0o077);print(json.dumps(evaluated(Path(sys.argv[1]).resolve(),sys.argv[2]),sort_keys=True,indent=2))
