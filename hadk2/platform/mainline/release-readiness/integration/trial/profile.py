"""Build and test the trial-only layout on real package files in scratch."""
import tempfile, runpy
from compose import *
import layout

def recipe(d):
    clean=json.loads(checked(d/'clean.json','435c09dbf190b96a1fbe2257121619deeae360dc2310b649b3bc1b12b2ac456c'))
    blob=checked(d.parent/'standalone-20261219/layout.json','25861ae01cedb3dec2ee691841adebec1de92f3c68aadd7a8bfe4d91d0e6968f')
    common=json.loads(blob)
    orig=common['profile']['files']
    need(common['package_header_count']==794 and orig['/etc/fstab'].count('/dev/sailfish/')==2,'prior profile')
    for path in clean['generated_files']:
        key='generated'+path
        orig[path]=checked(d/'clean-inputs'/key,clean['inputs'][key]).decode()
    controls=json.loads(checked(d/'manifest.json',CONTROL))
    for path,entry in controls['root_files'].items():
        if path not in orig:
            common['payload_sha256'][path]=entry['digest']
    common.update(package_header_count=clean['clean_rpms'],package_file_rows=clean['header_file_rows'],
                  trial_inputs=BIND,physical=False,acceptance=False,merged=False,overlay_trial=9)
    return (json.dumps(common,ensure_ascii=False,sort_keys=True,indent=2)+'\n').encode()

def sample(d,root,plan):
    # Select only the text not already available in the 86-file guard.
    c=payload(d)
    expected={**plan['payload_sha256'],**plan['required_targets']}
    names,original,_=layout.read_paths(d.parent/'standalone-20261219')
    items=layout.packaged_text(d.parent/'standalone-20261219',names,original,sorted(expected.keys()-c.keys()))
    for name,s in items.items():
        c[name]=(0o664 if name==layout.SSU else 0o644,s.encode())
    root.mkdir(mode=0o755)
    for k,(mode,body) in c.items():
        if k not in expected:continue
        need(sha(body)==expected[k],k)
        p=root/k[1:];p.parent.mkdir(parents=True,exist_ok=True)
        p.write_bytes(body);p.chmod(mode)
    for key,target in {**plan['profile']['remove_if_equal'],ETC+'quota_nld.service':'/dev/null',
                       ETC+'graphical.target.wants/'+SLOT:'../'+SLOT,
                       '/apex':'/android/apex','/vendor':'/android/vendor','/system':'/android/system'}.items():
        p=root/key[1:];p.parent.mkdir(exist_ok=True,parents=True);p.symlink_to(target)
    for key in ['dev','proc','run','sys','home']:(root/key).mkdir(mode=0o755)
    return len(expected)

def state(root):
    result={}
    for path in root.rglob('*'):
        s=path.lstat()
        data=(os.readlink(path) if path.is_symlink() else sha(path.read_bytes()) if path.is_file() else '')
        result[str(path.relative_to(root))]=(s.st_mode,s.st_uid,s.st_gid,data)
    return result

def exercise(d):
    w=work(d)
    api=runpy.run_path(str(HERE.parent/'standalone/stage.py'))
    blob=recipe(d)
    need((d/'trial-layout.json').read_bytes()==blob,'profile changed')
    plan=json.loads(blob)
    spec=json.loads(checked(d/'manifest.json',CONTROL))
    rejects=0
    with tempfile.TemporaryDirectory(prefix='marble-layout.',dir=d) as folder:
        root=Path(folder)/'isolated-view'
        total=sample(d,root,plan)
        start=state(root)
        def reject(func,*args):
            nonlocal rejects
            st=state(root)
            try:func(root,*args)
            except (ValueError,FileNotFoundError):pass
            else:raise ValueError('accepted invalid layout')
            need(st==state(root),'partial write')
            rejects+=1
        trial=api['stage_trial9']
        reject(api['stage'],blob)
        reject(trial,(w/'standalone-20261219/layout.json').read_bytes())
        reject(trial,blob.replace(b'# Marble volatile trial',b'/dev/sailfish/home /home'))
        for k in [IDENTITY,HOLD,'/etc/fstab',ETC+'sshd.socket',ETC+'home.mount','/run/marble-hardware']:
            p=root/k[1:]
            need(not os.path.lexists(p),'fixture')
            p.parent.mkdir(exist_ok=True,parents=True)
            p.write_bytes(b'keep')
            reject(trial,blob)
            p.unlink()
            while p.parent!=root and str(p.parent.relative_to(root)) not in start:
                p=p.parent;p.rmdir()
        for k in [LAUNCH+'select.sh',LAUNCH+'selected.sh',DROP,'/etc/modprobe.d/90-marble-ir-quarantine.conf',
                  DEP,ETC+SLOT,AUDIO+'snd-soc-aw88261.ko']:
            p=root/k[1:];old=p.read_bytes()
            p.write_bytes(old+b'X')
            reject(trial,blob)
            p.write_bytes(old)
        need(state(root)==start,'negative tests')
        undo,count=trial(root,blob)
        api['validate'](root,plan)
        for k,e in spec['root_files'].items():
            p=root/k[1:]
            need(not p.is_symlink() and sha(p.read_bytes())==e['digest'] and oct(stat.S_IMODE(p.stat().st_mode))==e['mode'],k)
        for k,target in spec['links'].items():need(os.readlink(root/k[1:])==target,k)
        need('/dev/' not in (root/'etc/fstab').read_text(),'volume leak')
        reject(trial,blob)
        undo()
        need(state(root)==start,'restore')
        for n in range(1,count+1):
            try:trial(root,blob,n)
            except InterruptedError:pass
            else:raise ValueError('missed injection')
            need(state(root)==start,'aborted step '+str(n))
            if n%5==0:time.sleep(.05)
        # An empty RPM ghost is the only other permitted fstab state.
        f=root/'etc/fstab'
        f.touch(mode=0o600);initial=state(root)
        undo,_=trial(root,blob);undo()
        need(initial==state(root),'empty fstab restore')
    return dict(profile=sha(blob),test_input_files=total,inspected_root_files=86,links_verified=15,
                rejected=rejects,interruptions=count,successful_restores=2,mounts_from_fstab=0,
                device_access=False,full_root=False,scriptlet_execution=False,release_accepted=False)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).absolute()
    work(d)
    if sys.argv[2:]==['--prepare']:
        b=recipe(d)
        with (d/'trial-layout.json').open('xb') as f:f.write(b)
        print(sha(b))
    else:
        need(len(sys.argv)==2,'DIR [--prepare]')
        print(json.dumps(exercise(d),sort_keys=True,indent=2))
