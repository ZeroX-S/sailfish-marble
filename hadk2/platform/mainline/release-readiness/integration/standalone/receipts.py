#!/usr/bin/env python3
"""Replay the empty-root transactions and the three private image receipts.
Reads metadata and small logs only. Does not start a VM or trust any reported
count without checking the underlying inventory.
"""
from collections import Counter
import hashlib,json,re,sys
from pathlib import Path
from rpmfiles import need

BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
SOURCE='marble-boot-sources-20261219-051358.log'
INVENTORY='2a410b71ed446357eeeee205076917ba1e2d128ee8d2fced05cbd87f2d556e56'
ROOTDB='dd66de7a3044ace1324c96cf44e1a4d8507281a5f877cbdd74be023199e2a3bf'
LINKS='825817487e2d9fbcc4f31a6c69370b8fbe3c691eddd07a8ff6690b2286bcc62e'
LIVE='402dea061974b48b8b4128451ece2e7060f79cad5dd40cdf1f99a88ef0d3de8c'
ORIGINAL='460cf138b3dc06ab3bc6abc9dd6df3c5fc81206cb37690b9b3dc9bc69cd7f231'
DEVICE='894f6ed359cded63a3f91246afc71c2077275b652521196a67ad6d403c16577a'
DONOR='c698b475be5361f48e1416c8e10499d723bc0583f3b26478a981ff3f8a0fe93f'
def digest(file):
    with file.open('rb') as s:return hashlib.file_digest(s,'sha256').hexdigest()
def lines(file,pin=None):
    if pin:need(digest(file)==pin,'digest '+file.name)
    return file.read_text().splitlines()
def exact(rows,*markers):
    for s in markers:need(rows.count(s)==1,s)

def inventory(d):
    need(digest(d/'inventory.json')==INVENTORY,'assembly inventory')
    rec=json.loads((d/'inventory.json').read_text())
    rows=rec['assembly']
    names={e['name']:e for e in rows}
    need(len(names)==len(rows)==len({r['sha256'] for r in rows})==794,'package list')
    need(rec['substitutions']==['droid-config-halium-marble'] and
         names['droid-config-halium-marble']['release']=='5.recovered1','configuration')
    need(names['adaptation-marble-native-aw88263s']['release']=='11.hadk2.2','candidate 11')
    need(names['kernel-adaptation-halium-marble-hadk2']['version']=='7.2.8','kernel')
    rows_tsv=['\t'.join(e[k] for k in ('name','arch','epoch','version','release','header')) for e in rows]
    need(lines(d/'expected.tsv')==rows_tsv,'expected.tsv')
    need(lines(d/'SHA256SUMS')==[e['sha256']+'  data/'+e['sha256']+'.rpm' for e in rows],'source map')
    official=sorted((e['sha256'],e['header']) for e in rows if e['group'].startswith('signed-index:'))
    listed=json.loads((d.parent/'signatures-20261219/materialized.json').read_text())['packages']
    need(len(official)==742 and official==sorted((e['sha256'],e['rpm_header']) for e in listed),'Jolla inventory')
    idx={e['sha256']+'.rpm':s for s,e in zip(rows_tsv,rows)}
    groups={}
    for label,n in [('core',720),('extras',32),('board',42)]:
        packages=lines(d/(label+'.lst'))
        need(len(packages)==n and sorted(set(packages))==packages,label)
        groups[label]={idx.pop(k) for k in packages}
    need(not idx,'RPM outside groups')
    return names,groups

def transactions(d,groups):
    b=lines(d/'boot3.log')
    exact(b,'RPM version 4.19.1.1','/usr/bin/xargs','package_manager=ready')
    need(len([s for s in b if ' data/' in s and s.endswith('.rpm') and not s.startswith('warning')])==29,'bootstrap')
    final=None;stages={};out={}
    for num in (2,3):
        p=d/f'results/standalone/root{num}-report'
        run=lines(d/f'run{num}.log')
        exact(run,'empty_root=yes|core=720|extras=32|adaptation=42','all_packages=dependency-test-pass',
              'verify_deltas=yes','assembled=pass|seed=0|packages=794|public_keys=2')
        if num==3:exact(run,'fingerprint=private-account|directories=2|global_identity=absent')
        seen=set();raw=[]
        for label,n in [('start',0),('early',16),('manager',74),('core',720),('extras',754),('installed',796)]:
            exact(run,f'{label}={n}')
            rows=lines(p/(label+'.tsv'))
            need(len(set(rows))==len(rows)==n and seen<=set(rows),label)
            if label in stages:need(stages[label]==rows,'database divergence '+label)
            stages[label]=rows
            if label=='start':continue
            need(all(len(r.split('\t'))==6 for r in rows),'RPM record')
            if label in ('early','manager'):need(set(rows)<groups['core'],label)
            if label=='core':need(set(rows)==groups['core'],label)
            if label=='extras':need(set(rows)-seen==groups['extras']|{r for r in rows if r.startswith('gpg-pubkey\t')},label)
            if label=='installed':need(set(rows)-seen==groups['board'],label)
            seen=set(rows)
            for ext in ('test','transaction'):
                log=lines(p/f'{label}-{ext}.log')
                need(not any(re.search(r'scriptlet failed|^error: (?!Cannot autolaunch D-Bus)|Failed dependencies:|not installed|exit status [1-9]',l,re.I) for l in log),label+' '+ext)
                raw.extend(log)
        records=lines(p/'installed.tsv',ROOTDB)
        if final is not None:need(records==final,'fresh roots')
        final=records
        need([l for l in records if not l.startswith('gpg-pubkey\t')]==lines(d/'expected.tsv'),'installation headers')
        exact(raw,'marble_display_defaults=verified|settings=5|scope=vendor-db',
              '/usr/lib64/dsme/iphb.so: OK','/usr/lib64/libsensordatatypes-qt5.so.1: OK')
        verify=lines(p/'all.verify',{2:'51d247408eb05b5e1a15bb2ea2be8177d107459c1b10e8fc9f7678adf06e638b',
                                     3:'dac511751f1c4b982652dd4c1bc1de3aa815dea2ebff308767175cef04b7b74d'}[num])
        owners=[l for l in raw if 'system does not exist' in l]
        need(len(owners)==(3 if num==2 else 0),'fingerprint accounts')
        need(not any(l.startswith('missing') for l in verify),'missing file')
        jobs=sorted({l.split()[1] for l in raw if l.startswith('add-oneshot: ') and l.endswith('job saved OK')})
        out[f'root{num}']=dict(header_digest=ROOTDB,verify_deltas=len(verify),timestamp_only=sum(l.startswith('.......T.') for l in verify),
                               fingerprint_owner_warnings=len(owners),capability_deltas=[l.split()[-1] for l in verify if l.startswith('........P')],
                               saved_jobs=jobs)
    combined=lines(d.parent/'combined-20261219/reports/lab10-install/installed.tsv',
                   '0dddf4736d9d4f14537e8b5d50db84783dc0a2d2c23768101eca4e0193e2364d')
    diff=set(combined)-set(final)
    need(len(diff)==2 and sorted(row.split('\t')[0] for row in diff)==['droid-config-halium-marble','gpg-pubkey'],'combined delta')
    for r in diff:
        if r.startswith('gpg-pubkey'):need(any(v.split('\t')[:5]==r.split('\t')[:5] for v in final),'imported keys')
    return dict(installs=out,stages={k:len(v) for k,v in stages.items()},shared_combined_headers=len(set(final)&set(combined)),
                root_has_no_seed=True,keys_reimported=2,original_configuration_recovered=False,
                database_equal=True,file_verification_clean=False)

def partition_receipts(d):
    rows=lines(d/'extract3.log',DONOR)
    exact(rows,'compare-trees.py: OK','unpack.sh: OK','vendor/firmware/vpu20_4v.mbn: OK',
          '/var/lib/marble-hadk/halium-api32/donor-verified/android-rootfs.img: OK','vendor.img: OK','odm.img: OK')
    tool=Path(__file__).resolve().parent
    for ref in lines(d/'unpack-inputs.sha256'):
        h,name=ref.split()
        need(name in ('unpack.sh','compare-trees.py') and digest(tool/name)==h,'receipt tool')
    need(len([s for s in rows if s.startswith('ro,nosuid,nodev,noexec,')])==3,'mount options')
    parsed=[json.loads(s) for s in rows if s.startswith('{')]
    need([r['part'] for r in parsed]==['system','vendor','odm'],'partition order')
    for r,n,entries,xattrs,links in zip(parsed,[2124,4537,39],[2725,5077,44],[2727,5087,44],[380,277,0]):
        exact(rows,'partition='+r['part']+f'|files={n}|entries={entries}|content=matched')
        need(r['entries']==entries and r['xattrs']==xattrs and r['symlinks']==links and
             sum(r['symlink_mode_normalizations'].values())==links,'partition stats')
        r['files']=n
    need(re.fullmatch(r'donor_root=verified\|api=32\|private=1\|records=extract\.[A-Za-z0-9]+',rows[-1]),'extract incomplete')
    return dict(sources=parsed,files=sum(r['files'] for r in parsed),entries=sum(r['entries'] for r in parsed),
                xattrs=sum(r['xattrs'] for r in parsed),merged_into_assembled_root=False,physical_partitions_modified=False)

def phone(d):
    facts=lines(d/'device.log',DEVICE)
    live=lines(d/SOURCE,LIVE)
    reference=lines(d/'phone-links.log',LINKS)
    for src in (live,reference,facts):
        need(src[0]=='boot='+BOOT and src[-1]=='end='+BOOT,'boot changed')
    for src in (facts,live):exact(src,'failed=0','kernel=7.2.8')
    exact(facts,'system_target=graphical.target','brand=Jolla','domain=sales','flavour=release','release=latest',
          'Device model is: marble','fstab=/dev/sailfish/root / ext4 defaults,noatime 0 1',
          'fstab=/dev/sailfish/home /home ext4 defaults,noatime,usrjquota=aquota.user,jqfmt=vfsv0 0 2')
    active={};skipped=[]
    for s in live:
        if not s.startswith('service='):continue
        fields=dict(t.split('=',1) for t in s.split('|') if t)
        name=fields['service']
        need(fields['Result']=='success' and fields['ExecMainStatus']=='0',name)
        stamp=int(fields['ActiveEnterTimestampMonotonic'])
        if fields['ActiveState']=='active':
            need(fields['ConditionResult']=='yes' and stamp>0,name)
            active[name]=stamp
        else:
            need(fields['ActiveState']=='inactive' and not stamp and fields['ConditionResult']=='no',name)
            skipped.append(name)
    need(len(active)==12 and skipped==['marble-dt2w','marble-ir','quota_nld'],'service states')
    need(active['mount-android']<active['droid-hal-init']<active['marble-halium-hwc2-session'],'display ordering')
    need(active['droid-hal-init']<active['marble-halium-modem']<active['ofono'],'modem ordering')
    exact(live,'path=/run/marble-hardware|kind=regular empty file|owner=0:0|mode=644',
          'path=/run/marble-halium/mounted|kind=regular empty file|owner=0:0|mode=644',
          'symlink=/system|/android/system','symlink=/vendor|/android/vendor','symlink=/apex|/android/apex')
    return dict(boot=BOOT,kernel='7.2.8',system_failed=0,active_since_us=active,
                inactive=skipped,graphical_target=True,candidate_running=False)

def verify(d):
    names,groups=inventory(d)
    return dict(scope='empty-root-rpm-and-extraction-receipts',handset=phone(d),transactions=transactions(d,groups),
                donors=partition_receipts(d),packages=len(names),sources=Counter(t['group'] for t in names.values()),
                candidate_activated=False,graphical_boot=False,production_changes=False,release_accepted=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
