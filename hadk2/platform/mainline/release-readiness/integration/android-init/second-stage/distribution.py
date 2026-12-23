#!/usr/bin/env python3
"""Publish the static installation inventory for this one private candidate.
All mutation tests use a new temporary directory on the workstation.
"""
from set10 import get,need,sha,checked,trial,material,ID,V9,V10,NEW,OLD,original,assemble,use
from transaction import control
import sys,json,os,time,tempfile,runpy,stat,re,collections
from pathlib import Path
S=Path(__file__).resolve().parent
A='/var/lib/marble-halium/partitions/'
MANIFEST='3ecd3fa7e6ba72066ba097b1a288f981b19adb551970d9ec2f6bfefd39842392'
def encode(obj):return (json.dumps(obj,ensure_ascii=False,indent=2,sort_keys=True)+'\n').encode()
def guards(d):
    data,parts=control(d)
    md=json.loads(checked(d/'control10/manifest.json',MANIFEST))
    need(parts['manifest.json']==encode(md),'profile manifest')
    p=d.parent/'paired-trial-20261219'
    proposal=json.loads(checked(p/'trial-layout.json','9159b50c5cd15333664a4a3eaa8c6d4f9960e5c942b7285b1909943dcdba92fc'))
    files=proposal['profile']['files']
    files.pop(material.IDENTITY)
    for path in (ID,'/etc/fstab',material.HOLD):
        files[path]=data[path][1].decode()
    for k,item in md['root_files'].items():
        if k not in files:
            need(k in proposal['payload_sha256'],k)
            proposal['payload_sha256'][k]=item['digest']
    proposal.update(trial_inputs=sha(parts['mobile.sha256']),overlay_trial=10)
    before={**proposal['payload_sha256'],**proposal['required_targets']}
    need(len(before)==99 and len(files)==4 and len(md['root_files'])==86,'coverage')
    shipped=checked(d/'case4/SHA256SUMS','c703a15251528cf85a1d35d3cc5d1f0a75ff34929fe84d9c2b1b7055be75e196')
    expected=b''.join((v+'  '+k[1:]+'\n').encode() for k,v in sorted(before.items()))
    need((sha(expected)+'  before.sha256\n').encode() in shipped,'target files')
    for key,value in files.items():
        need((sha(value.encode())+'  settings'+key+'\n').encode() in shipped,key)
    return data,md,proposal
def inventory(d,expected):
    archive=checked(d.parent/'paired-trial-20261219/clean-inputs/inventory.json','72c35227ef5596e251d1680b05168557803634787c9a60f83818dedd6c18881d')
    index=json.loads(archive)
    entries=index['assembly']
    row,=[k for k in entries if k['name']=='adaptation-marble-init-policy']
    item=d/'pack1/policy.rpm'
    need(row['sha256']==V9 and row['header']==OLD and sha(item.read_bytes())==V10,'upgrade')
    row.update(bytes=item.stat().st_size,sha256=V10,release='1.hadk2.10',header=NEW,relative=str(item.relative_to(d.parent)))
    base,pins,_=get(d)
    names=['\t'.join(r[k] for k in ('name','arch','epoch','version','release','header'))+'\n' for r in entries]
    installed=checked(d/'case4/installed.tsv','e7f8b4ae2fe4b4b7b0148f21416b0f9c65047d2b28e9d9697c4c1961adcb7417')
    need(pins['expected.tsv']==''.join(sorted(names)).encode()==b''.join(s for s in installed.splitlines(True) if not s.startswith(b'gpg-pubkey\t')),'independent rpmdb')
    need(len(entries)==795 and {s['sha256'] for s in entries}=={k[5:-4] for k in base},'RPM inputs')
    board={k:h for h,k in (x.split() for x in (d/'control10/mobile.sha256').read_text().splitlines()) if k.startswith(('board/','kernel/','hybris/new/'))}
    need(len(board)==49 and set(board.values())<={v['sha256'] for v in entries},'adaptation')
    files={};owners={};links={};mod=0;seen=0;firmware=[];declared=0
    hookrefs=[];paths=collections.defaultdict(list)
    for i,r in enumerate(entries):
        need(base['data/'+r['sha256']+'.rpm']==d.parent/r['relative'],'selected file')
        tags=assemble.read_package(d.parent,r)
        declared+=tags(1009)[0]
        for tag in (1023,1024,1151,1152,1065,5066,5076):
            try:bodies=tags(tag)
            except ValueError:continue
            if not bodies or not isinstance(bodies[0],str):continue
            for n,b in enumerate(bodies):
                if b:hookrefs.append((r['name']+'.'+str(tag),n,b))
        for (k,m,to,h,flags),u,g in zip(assemble.rpm_files(tags),tags(1039),tags(1040),strict=True):
            seen+=1
            paths[k].append(dict(name=r['name'],sha=h,user=u,group=g,ghost=bool(flags&64)))
            if flags&64:continue
            if k.startswith('/lib/modules/7.2.8-marble-hadk2/') and k.endswith('.ko'):
                need(len(h)==64 and r['name']=='kernel-adaptation-halium-marble-hadk2','unowned module')
                mod+=1
            if k.startswith(A) and not stat.S_ISDIR(m):firmware.append([k,r['name'],to,h])
            if stat.S_ISREG(m) and k in expected:
                need(k not in owners and h==expected[k]['digest'] and oct(stat.S_IMODE(m))==expected[k]['mode'],k)
                owners[k]=r['name']
            if stat.S_ISLNK(m) and k.startswith(('/etc/systemd/system/','/usr/lib/systemd/system/')):links[k]=to
        if i%50==0:time.sleep(.03)
    need(len(owners)==83 and set(expected)-owners.keys()=={material.HOLD,ID,'/etc/fstab'} and mod==1393,'root paths')
    previous=json.loads((original(d)/'hooks.json').read_text())
    need(len(hookrefs)==187 and [list(r) for r in hookrefs]==previous,'reviewed script bodies')
    ref=json.loads(checked(d.parent/'standalone-20261219/defaults.json','85a1aa94821da477464277beb7e26e77938a59d18016cce4467969d81921d02f'))
    problems=[a['row'] for a in ref['classification']]
    select={k:paths[k] for k in {ln.split()[-1] for ln in problems}}
    audit=runpy.run_path(str(trial.parent/'standalone/verify-defaults.py'))['classify']
    need(audit(problems,select)==ref['classification'],'RPM verify differences changed')
    need(len(select)==39 and len(problems)==40,'deltas')
    selected=sorted(list({n for n in paths if n.startswith(A)}))
    return {**pins,'installed.tsv':installed,'inventory.json':encode(index),'controls.json':encode(owners)},dict(
        rpm_inputs=795,groups=dict(collections.Counter(r['group'] for r in entries)),headers=797,board=len(board),kernel_modules=mod,
        rpm_file_rows=seen,declared_bytes=declared,reviewed_hooks=len(hookrefs),rpm_verify_rows=len(problems),
        verified_delta_owners=len(select),payload_collisions=firmware,donor_rpm_paths=selected,source_sums=sha(pins['SHA256SUMS']))
def test(d,plan,entries,spec):
    # Reuse only the generic scratch directory guards. No unpinned plan is
    # accepted, and the v9 gate remains read-only and must reject v10.
    api=runpy.run_path(str(trial.parent/'standalone/stage.py'))
    old=runpy.run_path(str(trial/'profile.py'))
    f=old['sample']
    g=f.__globals__
    before=g['payload']
    def original_state(path,x):
        require=api['require']
        require(x==encode(plan),'selected profile')
        require(sha(x)==TARGET_PIN,'trial layout')
        require(plan['overlay_trial']==10 and set(plan['profile']['files'])=={ID,material.HOLD,'/etc/fstab','/etc/ssu/ssu.ini'},'settings')
        require(not any(row.strip() and not row.lstrip().startswith('#') for row in plan['profile']['files']['/etc/fstab'].splitlines()),'home mount')
        api['check_root'](path)
        for base in (material.ETC,material.LIB,'/usr/local/lib/systemd/system/','/etc/systemd/system.control/'):
            for name in ('home.mount','home.automount'):
                require(not os.path.lexists(api['path_in'](path,base+name)),'home override')
        require(not os.path.lexists(api['path_in'](path,material.IDENTITY)),'old profile')
    def activate(root,blob,stop=None):
        original_state(root,blob)
        return api['_apply'](root,plan,stop)
    blob=encode(plan)
    negative=0
    with tempfile.TemporaryDirectory(prefix='marble-layout.',dir=d) as stage:
        root=Path(stage)/'isolated-view'
        try:
            g['payload']=lambda _:entries.copy()
            count=f(d.parent/'paired-trial-20261219',root,plan)
        finally:g['payload']=before
        need(count==99,'test fixture')
        state=old['state'];start=state(root)
        def reject(call,*args):
            nonlocal negative
            pre=state(root)
            try:call(root,*args)
            except (FileNotFoundError,ValueError):pass
            else:raise ValueError('false staging success')
            need(state(root)==pre,'partial rollback')
            negative+=1
        reject(api['stage'],blob)
        reject(api['stage_trial9'],blob)
        reject(activate,(d.parent/'paired-trial-20261219/trial-layout.json').read_bytes())
        reject(activate,blob.replace(b'# Marble volatile trial',b'/dev/sailfish/home /home'))
        for k in (ID,material.IDENTITY,material.HOLD,'/etc/fstab',material.ETC+'sshd.socket',material.ETC+'home.automount',material.ETC+'home.mount','/run/marble-hardware'):
            p=root/k[1:]
            need(not os.path.lexists(p),k)
            p.parent.mkdir(parents=True,exist_ok=True)
            p.write_bytes(b'keep')
            reject(activate,blob);p.unlink()
            while p.parent!=root and str(p.parent.relative_to(root)) not in start:
                p=p.parent;p.rmdir()
        for k in (material.LAUNCH+'prepare.sh',material.DROP,material.DEP,material.ETC+material.SLOT,material.AUDIO+'snd-soc-aw88261.ko'):
            p=root/k[1:]
            saved=p.read_bytes()
            p.write_bytes(saved+b'X')
            reject(activate,blob)
            p.write_bytes(saved)
        need(state(root)==start,'unchanged negative tests')
        undo,n=activate(root,blob)
        api['validate'](root,plan)
        for k,item in spec['root_files'].items():
            p=root/k[1:]
            need(not p.is_symlink() and sha(p.read_bytes())==item['digest'] and oct(stat.S_IMODE(p.stat().st_mode))==item['mode'],k)
        for k,target in spec['links'].items():need(os.readlink(root/k[1:])==target,k)
        reject(activate,blob)
        undo()
        need(state(root)==start,'rollback of staged controls')
        for pos in range(1,n+1):
            try:activate(root,blob,pos)
            except InterruptedError:pass
            else:raise ValueError('interruption missed')
            need(state(root)==start,'partial write '+str(pos))
            time.sleep(.025)
    need(not os.path.lexists(stage),'scratch cleanup')
    return dict(changed_operations=n,rollback_interruptions=n,negative_controls=negative,removed=True)
TARGET_PIN='fe746ba9ac2433f74578e2b0dafef970966ebf2a7054c7beaf3d188cabef4e90'
def main():
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    entries,spec,plan=guards(d)
    inputs,report=inventory(d,spec['root_files'])
    if sys.argv[2:]==['--inventory']:
        print(sha(encode(plan)),report);return
    inputs['trial-layout.json']=encode(plan)
    report['layout']=test(d,plan,entries,spec)
    inputs['report.json']=encode(report)
    inputs['index.sha256']=assemble.sha_lines(inputs)
    out=d/'release10'
    if sys.argv[2:]==['--prepare']:out.mkdir()
    else:need(sys.argv[2:]==['--check'],'arguments')
    for k,b in inputs.items():
        if sys.argv[2]=='--prepare':(out/k).write_bytes(b)
        need((out/k).read_bytes()==b,k)
    print(encode(report).decode(),end='')
if __name__=='__main__':main()
