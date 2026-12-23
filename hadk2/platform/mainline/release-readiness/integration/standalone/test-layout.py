#!/usr/bin/env python3
"""Real unit payloads, synthetic file layout. Never starts services."""
import json,os,sys,stat,hashlib,tempfile
from pathlib import Path
from layout import (BOOT,USR,ETC,MARK,SSH,QUOTA,IR,FSTAB,SSU,read_paths,validate,packaged_text,
                    payload_checks,assert_delta,config)
from receipts import lines,need,inventory
from stage import load,stage,PIN,preflight,validate as post,UNIT,UNIT_HASH

def fixture(root,plan,data):
    root.mkdir()
    for key,txt in data.items():
        dest=root/key[1:]
        dest.parent.mkdir(parents=True,exist_ok=True)
        dest.write_text(txt)
        dest.chmod(0o664 if key==SSU else 0o644)
    for key,target in {**plan['profile']['remove_if_equal'],ETC+'quota_nld.service':'/dev/null',
                       ETC+'graphical.target.wants/'+UNIT:'../'+UNIT,
                       '/apex':'/android/apex','/vendor':'/android/vendor','/system':'/android/system'}.items():
        dest=root/key[1:]
        dest.parent.mkdir(parents=True,exist_ok=True)
        dest.symlink_to(target)

def snapshot(root):
    records={}
    for dest in root.rglob('*'):
        key=str(dest.relative_to(root));s=dest.lstat()
        data=os.readlink(dest) if dest.is_symlink() else hashlib.sha256(dest.read_bytes()).hexdigest() if dest.is_file() else ''
        records[key]=(s.st_mode,s.st_uid,s.st_gid,data)
    return records
def must_reject(fn,*args):
    try:fn(*args)
    except (ValueError,FileNotFoundError):return
    raise ValueError('bad input accepted '+fn.__name__)

def exercise(d):
    blob=(d/'layout.json').read_bytes()
    plan=load(blob)
    names,table,count=read_paths(d)
    policy,providers,pins=validate(d,names,table)
    need(plan['profile']==policy and plan['provider']==providers and plan['boot_files']==pins,'profile out of sync')
    data=payload_checks(d,names,table)
    data.update(packaged_text(d,names,table,sorted(set(policy['wants'].values())-data.keys())))
    data.update(packaged_text(d,names,table,[ETC+UNIT]))
    need(hashlib.sha256(data[ETC+UNIT].encode()).hexdigest()==UNIT_HASH,'packaged slot service')
    with tempfile.TemporaryDirectory(prefix='marble-layout.') as folder:
        root=Path(folder).resolve()/'isolated-view'
        fixture(root,plan,data)
        preflight(root,plan)
        before=snapshot(root)
        undo,steps=stage(root,blob)
        post(root,plan)
        done=snapshot(root)
        late=(root/MARK[1:]).with_name('zz-conflict.conf')
        late.write_text('[Unit]\nConditionPathExists=\n')
        must_reject(post,root,plan)
        late.unlink()
        need(done==snapshot(root),'post-stage conflict')
        must_reject(stage,root,blob)
        need(done==snapshot(root),'changed on double stage')
        undo()
        need(before==snapshot(root),'rollback')
        for i in range(1,steps+1):
            try:stage(root,blob,i)
            except InterruptedError:pass
            else:raise ValueError('stop not observed')
            need(snapshot(root)==before,'interrupted rollback at '+str(i))
        # Empty fstab ghost and pre-existing empty mountpoint.
        (root/'etc/fstab').touch(mode=0o600)
        (root/'android').mkdir()
        alternate=snapshot(root)
        undo,_=stage(root,blob)
        undo()
        need(alternate==snapshot(root),'alternate rollback')
        (root/'etc/fstab').unlink()
        (root/'android').rmdir()
        rejected=[]
        def reject(name,raw=blob):
            initial=snapshot(root)
            must_reject(stage,root,raw)
            need(snapshot(root)==initial,'partial mutation '+name)
            rejected.append(name)
        reject('profile-edited',blob.replace(b'registered=false',b'registered=true'))
        for k in (SSU,ETC+'marble-ir.service.d/90-quarantine.conf','/etc/modprobe.d/90-marble-ir-quarantine.conf',
                  ETC+'marble-halium-hwc2-session.service',ETC+'marble-halium-physical-radio@.service',
                  USR+'droid-hal-init.service','/usr/libexec/marble-official/mount-android'):
            p=root/k[1:]
            p.write_text('changed')
            reject('modified '+k)
            p.write_text(data[k])
        for k in (SSH,IR,MARK,FSTAB,'/run/marble-hardware'):
            p=root/k[1:]
            p.parent.mkdir(exist_ok=True,parents=True)
            p.write_text('preserve')
            reject('existing '+k)
            p.unlink()
        service=root/(ETC+UNIT)[1:]
        service.write_text(data[ETC+UNIT]+'\n')
        reject('modified slot service')
        service.write_text(data[ETC+UNIT])
        service.chmod(0o666)
        reject('slot service mode')
        service.chmod(0o644)
        want=root/(ETC+'graphical.target.wants/'+UNIT)[1:]
        want.unlink();want.symlink_to('../different.service')
        reject('slot activation target')
        want.unlink();want.symlink_to('../'+UNIT)
        for key in (ETC+UNIT+'.d',ETC+'marble-ab-.service.d',USR+UNIT+'.d',USR+'service.d'):
            p=root/key[1:]
            p.mkdir(exist_ok=True)
            override=p/'zz-extra.conf'
            override.write_text('[Unit]\nConditionPathExists=\n')
            reject('competing drop-in '+key)
            override.unlink();p.rmdir()
        place=root/(ETC+UNIT+'.d')[1:]
        place.symlink_to(root/'etc')
        reject('indirect slot drop-in')
        place.unlink()
        quota=root/QUOTA[1:]
        quota.unlink();quota.symlink_to('/different.service')
        reject('unexpected quota link')
        quota.unlink();quota.symlink_to(USR+'quota_nld.service')
        p=root/'android';p.symlink_to('/android')
        reject('indirect mount');p.unlink()
        p.mkdir(); (p/'file').touch();reject('occupied mount')
        (p/'file').unlink();p.rmdir()
        redirect=root/'etc/ssu'
        saved=root.parent/'saved';redirect.rename(saved);redirect.symlink_to(saved)
        original=snapshot(saved)
        reject('indirect parent')
        need(original==snapshot(saved),'changed external path')
        redirect.unlink();saved.rename(redirect)
        must_reject(preflight,root.parent,plan)
        rejected.extend(['non-lab root','already staged'])
    return dict(scope='host-temporary-tree',profile_digest=PIN,source_boot=BOOT,initial_policy_paths=len(data),
                slot_service=UNIT_HASH,late_conflict_refused=True,
                links=len(policy['wants']),masks=len(policy['mask']),preflight_rejections=rejected,
                rollbacks=2,injected_exceptions=steps,exceptions_rolled_back=steps,
                compares='file content, mode, ids and symlink destinations',target_code_executed=False,
                physical=False,services_started=0,full_root_tested=False,power_loss_tested=False)
if __name__=='__main__':print(json.dumps(exercise(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))

