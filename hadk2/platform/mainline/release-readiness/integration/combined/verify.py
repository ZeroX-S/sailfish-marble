#!/usr/bin/env python3
"""Validate the two clean installs, upgrade, rollbacks, and separate boot proof."""
from pathlib import Path
import runpy,sys,json,hashlib,re
here=Path(__file__).resolve().parent
boot=runpy.run_path(str(here/'boot.py'))
check=boot['check'];digest=boot['digest']
def exact(s,*tokens):
    for marker in tokens:check(s.splitlines().count(marker)==1,marker)
def records(file):
    rows=file.read_text().splitlines()
    check(len(set(rows))==len(rows) and all(len(i.split('\t'))==6 for i in rows),'inventory')
    return set(rows)
def rollback(d,act,prior,title,n,files):
    a=d/'reports'/('lab9-'+act)
    b=d/'reports'/('lab9-'+prior)
    before=json.loads((b/'snapshot.json').read_text())
    after=json.loads((a/'raw.json').read_text())
    changes=json.loads((a/'changes.json').read_text())
    check(before.keys()==after.keys() and len(before)==files,act+' scope')
    check(sorted(k for k,v in before.items() if v!=after[k])==changes==['/etc/dconf/db/vendor-variant','/var/cache/ldconfig/aux-cache'],'generated files')
    check((b/'snapshot.json').read_bytes()==(a/'snapshot.json').read_bytes(),act+' files')
    check((b/'semantic.sha256').read_bytes()==(a/'semantic.sha256').read_bytes(),act+' defaults')
    check(records(b/(title+'.tsv'))==records(a/'returned.tsv') and len(records(a/'returned.tsv'))==n,act+' packages')
    s=(d/('lab9-'+act+'.log')).read_text()
    exact(s,'system_defaults_and_ldconfig=identical','scoped_snapshot=identical',
          'offline_operation='+act+'|root=lab9|result=0','returned='+str(n))
    return dict(files=files,original_headers=n,restored_generated_files=changes)
def verify(d):
    prev=d.parent/'integration-20261219/monitor/lab8-install'
    final=d/'reports/lab10-install/installed.tsv'
    check(digest(final)=='0dddf4736d9d4f14537e8b5d50db84783dc0a2d2c23768101eca4e0193e2364d','combined headers')
    check(digest(d/'final.sha256')=='b9115a6c699dc0f033ba5d4ec7e8295159b8b5c186382bdcb7113ec25f047857','manifest')
    rows=(d/'final.sha256').read_text().splitlines()
    check(len(rows)==42 and sum('  board/' in row for row in rows)==41,'board inventory')
    older=records(prev/'installed.tsv'); current=records(final)
    check(len(current)==796 and len(current&older)==794,'baseline agreement')
    check([row.split('\t')[0] for row in older-current]==['adaptation-marble-dsme-temperature'],'old module')
    check({row.split('\t')[0] for row in current-older}=={'adaptation-marble-usb-modes','adaptation-marble-dsme-temperature'},'new modules')
    updates={'adaptation-marble-usb-modes-0.86.0+mer71-1.aarch64.rpm':d.parent/'mtp-20261219/adaptation-marble-usb-modes-0.86.0+mer71-1.aarch64.rpm',
             'adaptation-marble-dsme-temperature-0.1-1.hadk2.4.aarch64.rpm':d.parent/'sleep-20261219/timing-rpm/updated.rpm'}
    for name,file in updates.items():check(digest(file)+'  board/'+name in rows,name)
    exact((d/'start.log').read_text(),'revision3=pass|kernel=1|adaptation=41|graphics=6|total=48|installed=796|overlay=1|physical=0')
    for tag in ('lab9-install','lab9-upgrade','lab10-install'):
        out=d/'reports'/tag
        check((out/'installed.tsv').read_bytes()==final.read_bytes() and (out/'defaults').read_bytes()==(prev/'defaults').read_bytes(),tag)
        check((out/'candidate.verify').read_text()=='.......T.    /usr/share/ssu/board-mappings.d/10-marble.ini\n','SSU')
        check((out/'config.verify').stat().st_size==0,'config package drift')
        root,op=tag.split('-')
        s=(d/(tag+'.log')).read_text()
        exact(s,'integrated_install=pass|upgrade=48|unchanged_config=1|scripts=enabled|rootfs_only=1',
              'ssu_mapping=timestamp-only|content=verified|trigger=touch',
              '/usr/lib64/dsme/marble-iphb.so: OK','/usr/libexec/marble-usb/usb_moded: OK',
              'offline_operation='+op+'|root='+root+'|result=0','installed=796')
        check(s.count('remove failed: No such file or directory')==(8 if op=='upgrade' else 0),'legacy links')
    details=dict(release_accepted=False,physical_changes=False,stock_abi_upgraded_on_phone=False,
                 new_set=48,board=41,kernel=1,hybris=6,header_count=796,common_headers=794,
                 clean_installs=2,legacy_upgrades=1,headers=digest(final),
                 uninstalled=rollback(d,'undo','prepare','prepared',754,23406),
                 downgraded=rollback(d,'downgrade','legacy','legacy',794,25866))
    return details
def complete(d):
    result=verify(d)
    run=d/'boot1'
    info=json.loads((run/'boot.json').read_text())
    check(info['root']==digest(d/'lab10-qemu.ext4') and info['root']+'  lab10-qemu.ext4' in (d/'export.log').read_text().splitlines(),'image')
    check(info['fit']==boot['pins']['p4'][1] and info['kernel']=='5a6c14eb70697d5e1483cdae6019ab031ef87d9ce1cf4637161006105478fde0' and
          info['initramfs']=='27a2cdfa4bba27f693a54c9dce4c2107124025f9008e449f5173f28785641502','boot pair')
    check(info['inventory']==796 and info['boots']==2 and info['modules']==1393 and not info['physical'] and not info['hardware_service_activation'],'scope')
    exact((run/'setup.log').read_text(),'fixture_created=pass','fixture_result=0')
    for i in range(2):
        s=(run/f'boot{i}.log').read_text()
        boot['valid'](s)
    negative=['guest_assert_rc=0','packages=796','kernel_modules=1393','mounted_root=','fd_count=2',
              'dsme=1.hadk2.4','usb=mer71-1','/usr/lib64/dsme/marble-iphb.so: OK','/usr/libexec/marble-usb/usb_moded: OK']
    for marker in negative:
        try:boot['valid'](s.replace(marker,'missing',1))
        except ValueError:continue
        raise ValueError('missed '+marker)
    return dict(result,boot=info,negative_checks=len(negative))
if __name__=='__main__':print(json.dumps(complete(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
