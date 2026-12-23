#!/usr/bin/env python3
"""Require both disposable roots, measured handset inputs and reverse transactions."""
from receipts import *
def replay(text,missing):
    run=single(text,r'^run=(marble-board\.\w{8})\|boot='+BOOT+r'\|kernel=7\.2\.8$')
    once(text,'limits=cpu0|nice=19|ram_mib=832|jobs=1','SHA256SUMS: OK','target_abi=7.2.8-marble-hadk2',
        'input=verified|packages=96|device_headers=795|board_headers=40|static_deltas=10|absent_links=8',
        'baseline=verified|static_files=1135|overlay=10|radio=template','negative=missing-kernel-rejected',
        'negative=early-kernel-removal-rejected','negative=downgrade-before-policy-removal-rejected',
        'removed=policy|root=upgrade|headers=797|payload_paths=0','removed=policy|root=clean|headers=754|payload_paths=0',
        'rollback=verified|headers=795|static_state=24456cd676b7eaab0baa554d38061ee82304d838a6077f0e7c31fab2c492017b|old_abi=restored',
        'template=verified','clean_hybris=upgrade-and-downgrade-verified|packages=6','after_clean_erase=754','clean_static=46',
        'clean_board=verified|base_headers=754|rpm_install_verify_erase=44|scriptlets=not_executed|os_image=not_tested',
        'mobile_pair=verified|headers=798|common=797|substitution=droid-config-halium-marble|candidate_only=49|hybris=6',
        'cleanup=0','transfer_cleaned=yes|rc=0','phone_exit=0',
        'sailfish_test=ready|run='+run+'|scope=tmpfs-board-rpm|production_modified=0|boot_changed=0')
    need(text.endswith('transfer_cleaned=yes|rc=0\nphone_exit=0\n'),'termination')
    paths=re.findall(r'^warning: file (\S+): remove failed: No such file or directory$',text,re.M)
    need(len(paths)==text.count('warning:')==len(set(missing))==8 and sorted(paths)==sorted(missing),'legacy warning inventory')
    need(not re.search(r'^(error:|failed|stage_refused|fatal|traceback)',text,re.I|re.M),'failure marker')
    budgets=re.findall(r'^budget=(\w+)\|bat=(\d+)\|available_kib=(\d+)\|used_kib=(\d+)$',text,re.M)
    need([b[0] for b in budgets]=='entry unpacked checked clone upgrade installed policy downgrade erase_kernel base clean installed policy erase_all completed'.split(),'budget order')
    high=max(int(b[1]) for b in budgets)
    low=min(int(b[2]) for b in budgets)
    peak=max(int(b[3]) for b in budgets)
    need(high<355 and low>5000000 and 146000<peak<=832*1024,'phone budgets')
    for key in ('before','after'):need(int(single(text,r'^'+key+'_temp=(\\d+)$'))<355,'temperatures')
    order=['negative=missing-kernel','installed_policy=upgrade','delivery=verified|root=upgrade','board=upgrade',
        'negative=early-kernel','negative=downgrade-before','removed=policy|root=upgrade','rollback=verified',
        'installed_policy=clean','delivery=verified|root=clean','board=clean','removed=policy|root=clean',
        'clean_board=verified','mobile_pair=verified','cleanup=0','sailfish_test=ready','phone_exit=0']
    cursor=0
    for label in order:
        cursor=text.index('\n'+label,cursor)+len(label)+1
    for role in ['upgrade','clean']:
        start='script_body=pre|root='+role+'|board=3|distribution=6|transaction_scripts=off'
        end='board='+role+'|rpm_verify=43|kernel_modules=1393|loose=103|legacy_links=0|appledouble=0|scripts=disabled|dependencies=checked'
        once(text,start,end)
        segment=text.split(start)[1].split(end)[0]
        once(segment,'hybris='+role+'|packages=6|verify=pass|new_graphics=1',
            'installed_policy='+role+'|header='+HEADER+'|hooks=absent',
            *[k+': OK' for k in ['usr/libexec/marble-als/mce','usr/lib/systemd/system/mce.service.d/99-marble-light.conf',
             'usr/lib64/marble-als/libalssensor-qt5.so','usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so',
             'usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf','usr/libexec/marble-usb/usb_moded','usr/lib64/dsme/marble-iphb.so']])
        exercise(segment,role)
    for line in ('pre: OK','bin/busybox: OK','ExecStart=/usr/libexec/marble-als/mce --systemd'):
        need(text.splitlines().count(line)==2,line)
    return dict(run=run,board=42,kernel=1,kernel_modules=1393,hybris=6,packages=49,headers=798,common=797,
        restored=[795,754],policy_preparations=6,policy_reverts=6,rejections_per_root=16,
        legacy_warnings=8,other_warnings=0,transaction_scripts=False,
        max_battery_deci_c=high,min_available_kib=low,max_sampled_tmpfs_kib=peak,budget_samples=len(budgets))
def negative(text,missing):
    phrases=['limits=cpu0','SHA256SUMS: OK','packages=96','negative=missing-kernel-rejected',
        'early-kernel-removal-rejected','downgrade-before-policy-removal-rejected',BOOT,missing[0],
        'rollback=verified','removed=policy|root=upgrade','removed=policy|root=clean','candidate_only=49',
        'common=797','after_clean_erase=754','transfer_cleaned=yes','phone_exit=0','cleanup=0','production_modified=0',
        'transaction_scripts=off','pre: OK','kernel_modules=1393','new_graphics=1','synthetic_device_numbers=matched',
        'hybris=clean','hybris=upgrade','budget=policy','budget=completed','activation=0','stage=reverted','parser=STOPPED',
        'installed_policy=clean','installed_policy=upgrade','scriptlets=not_executed',HEADER,CONFIG,'roles=host-verified',
        'rpm_verify=43','original=unchanged',*[('refused='+p.split(':')[0]+'|reason=') for p in NO]]
    for k in phrases:
        need(k in text,k)
        try:replay(text.replace(k,'INVALID',1),missing)
        except ValueError:continue
        raise ValueError('missing evidence accepted: '+k)
    return len(phrases)
def phone(s,refs):
    once(s,'delivery=clean|policy=absent|mounts=absent|tmpfs_gone=1','packages=795','MainPID=1417','NRestarts=0','ActiveState=active',
        'package '+NAME+' is not installed','temporary_paths=0','temporary_mounts=0','failed=0','health_worker=absent',
        'boot='+BOOT+'|lxc=1445','end='+BOOT+'|lxc=1445','boot='+BOOT,'observed=vendor.boot-hal-1-2|restarting',
        'observed=vendor.ipacm|restarting','observed=health-hal-2-1|',BASE+'  '+CONF,CODEC_PIN+'  '+CODEC,
        PREFIX+'  /usr/share/marble-halium/android.conf',PIN[BIN+'start-android']+'  /'+BIN+'start-android',
        'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    need(s.count('audio11=')==1 and len(set(re.findall(r'^([-.a-z0-9]+[.]ko): OK$',s,re.M)))==6,'audio modules')
    need(sorted(procs(s))==sorted(refs) and len(refs)==7,'service identities')
    need(len(re.findall(r'^live=(?:binder|hwbinder|vndbinder)\|node=1f9:[123]\|mount=46\|ino=[456]$',s,re.M))==3,'devices')
    temp=single(s,r'^screen=4\|temperature=(\d+)$')
    return dict(stable_processes=7,screen=4,temperature=int(temp),audio=11,modules=6,packages=795,android_pid=1445,
        restarting=['vendor.boot-hal-1-2','vendor.ipacm'],health_started=False)
def audit(d):
    need(accepted(d)==json.loads((d/'verified.json').read_text()),'replay initial receipts')
    root=d/'joint1'
    for k,b in files(d).items():need((root/k).read_bytes()==b,k)
    rows,vers=metadata(d)
    need(rows['exercise.sh']==EXERCISE and rows[NEW]==RELEASE,'added material')
    replacements(d,rows,vers)
    with tarfile.open(d.parent/'sensor-events-20261219/integration/mobile.tar','r:') as t:
        missing=t.extractfile('absent').read()
        need(sha(missing)==rows['absent'],'links')
    sent=json.loads((root/'sent.json').read_text())
    need(sent['bytes']==150097920 and sent['limit']==1048576 and sent['bytes']/sent['elapsed']<=sent['limit'],'bandwidth')
    need(sent['sha256']=='9d2ec7b13463eb456eb0adefd87e4b89ded91025e9847f0416757bcbc91aedef','joint stream')
    full=checked(root/'run.log','a2c4f094f5a9875ac85262a8409370d97ded9bda455e963c118e5d98f80f3e8e').decode()
    result=replay(full,missing.decode().splitlines())
    count=negative(full,missing.decode().splitlines())
    post=checked(d/'delivery-final-20261219-092505.log','9e877c0220d976e1d5ad7dbc394f3593d42da2fa8b5587171d5297ce0e9eac81').decode()
    inv=(d/INV).read_text()
    for f in ('/usr/libexec/marble-startup/prepare-graphics.sh','/etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf'):
        digest=single(inv,'^([a-f0-9]{64})  '+re.escape(f)+'$')
        once(post,digest+'  '+f)
    return dict(boot=BOOT,revision=7,policy_sha256=RELEASE,assembly=result,post=phone(post,procs(inv)),stream=sent,
        negative_evidence_tests=count,rpm_install_on_production=False,android_policy_active=False,
        real_boot=False,real_partition_rollback=False,release_accepted=False)
if __name__=='__main__':
    print(json.dumps(audit(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
