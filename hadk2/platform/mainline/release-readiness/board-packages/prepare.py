"""Build an offline versioned RPM payload set from audited device files.
Never install on or change the running phone. Linux case-sensitive fs only.
"""
import hashlib,os,re,sys,tarfile,io,shutil,json,collections,subprocess,tempfile,gzip
from pathlib import Path
ABI=os.environ.get('MARBLE_BOARD_ABI','hadk1')
if ABI not in ('hadk1','hadk2'):raise ValueError('unsupported board ABI')
REV=os.environ.get('MARBLE_BOARD_REV','1' if ABI=='hadk2' else '2')
if (ABI,REV) not in (('hadk1','2'),('hadk2','1'),('hadk2','2')):raise ValueError('unsupported revision')
FIX_DEFAULTS=ABI=='hadk2' and REV=='2'
V='7.2.8-marble-'+ABI
R=Path('../release-tree')
K=R/'lib/modules'/V
S=Path('stock')
C=Path('../root-candidate')
N=Path('staged')
def check(ok,msg):
    if not ok:raise ValueError(msg)
def sha(b):return hashlib.sha256(b).hexdigest()
def digest(p):return sha(p.read_bytes())
def name(f):return Path(f).stem.replace('-','_')
def read_index():
    packages=json.loads(Path('inputs.json').read_text())
    inventory={p:{} for p in packages};owner={}
    for l in Path('packages.log').read_text().splitlines():
        if l.startswith('pkg|'): pkg=l.split('|')[1]
        elif l.startswith('file|') and pkg in packages:
            _,f,mode,user,group,h,link,flags=l.split('|')
            check(user==group=='root' and f.startswith('/') and '..' not in Path(f).parts,f)
            p=S/f[1:]
            if mode.startswith('10'):check(not p.is_symlink() and digest(p)==h,f)
            elif mode.startswith('12'):check(p.is_symlink() and os.readlink(p)==link,f)
            elif mode.startswith('4'): check(p.is_dir(),f)
            else:raise ValueError(mode)
            inventory[pkg][f]=dict(mode=mode,flags=int(flags),link=link,user=user,group=group,hash=h)
            if not p.is_dir():check(f not in owner,'duplicate '+f)
            owner[f]=pkg
    for p,record in packages.items():
        rpm=Path('inputs')/(record['nevra']+'.rpm')
        check(record['sha256']==digest(rpm),p)
        check(subprocess.check_output(['rpm','-qp','--qf','%{SHA1HEADER}',rpm],text=True)==record['header'],p+' header')
    return inventory,owner
def valid_modules():
    cov=json.loads((R/'coverage.json').read_text())
    check(cov['release']==V and cov['covered']==138 and cov['module_count']==1393,'bad ABI')
    mods={n:K/m['path'] for n,m in cov['by_name'].items()}
    for key,p in mods.items():check(digest(p)==cov['by_name'][key]['sha256'],p)
    return mods
def repack(src,dst,mods,kind):
    # Only in-memory, regular members. Never follow entries from firmware archives.
    with tarfile.open(src) as tar:
        members=list(tar)
        check(all(m.isfile() or m.isdir() for m in members),'non-file in '+kind)
        entries={str(Path(m.name)):tar.extractfile(m).read() for m in members if m.isfile()}
        check(len(entries)==sum(m.isfile() for m in members),'ambiguous tar paths')
    changed=dict(entries); protected=[];kmods=[]
    for k,blob in entries.items():
        check(not k.startswith('/') and '..' not in Path(k).parts,k)
        if k.endswith('.ko'):
            new=mods[name(k)]
            changed[k]=new.read_bytes()
            kmods.append(k)
        elif k=='modules/r35-inputs.list':
            paths=blob.decode().splitlines()
            check(all(x.startswith('7.2.8/') and x.endswith('.ko.zst') for x in paths),paths)
            changed[k]=''.join(V+'/'+str(mods[name(x[:-4])].relative_to(K))+'\n' for x in paths).encode()
        elif not k.endswith('SHA256SUMS'):protected.append(k)
    check(len(kmods)==(11 if kind=='typec' else 13),kind)
    verified=set()
    for k,blob in entries.items():
        if not k.endswith('SHA256SUMS'):continue
        updated=[]
        for line in blob.decode().splitlines():
            h,filename=line.split('  ',1)
            target=str(Path(k).parent/filename)
            check(sha(entries[target])==h,('archive input',kind,target))
            updated.append(sha(changed[target])+'  '+filename+'\n')
            verified.add(target)
        changed[k]=''.join(updated).encode()
    check(set(kmods)<=verified,'uncovered embedded modules')
    with dst.open('wb') as file,gzip.GzipFile(fileobj=file,mode='wb',mtime=0,filename='') as stream,tarfile.open(fileobj=stream,mode='w') as tar:
        for m in members:
            b=changed[str(Path(m.name))] if m.isfile() else b''
            m.size=len(b);tar.addfile(m,io.BytesIO(b) if m.isfile() else None)
    with tarfile.open(dst) as tar:
        for m in tar:
            if not m.isfile():continue
            k=str(Path(m.name));content=tar.extractfile(m).read()
            check(content==changed[k],k)
            if k in protected:check(content==entries[k],k)
    return dict(modules=len(kmods),members_unchanged=len(protected),verified=len(verified),sha256=digest(dst))
def execute(n):
    inv,owner=read_index()
    mods=valid_modules()
    subprocess.run(['sha256sum','--quiet','-c','../root-candidate.sha256'],cwd=C,check=True)
    files=[p for p in C.rglob('*') if p.is_file()]
    check(len(files)==157,'unexpected staged payload')
    d=N.parent
    shutil.copytree(S,n,symlinks=True)
    debris=[p for p in n.rglob('._*') if p.is_file()]
    check(len(debris)==214,'unexpected apple-double count')
    for p in debris:p.unlink()
    removed=[]
    def drop(rel):
        f=n/rel[1:]
        check(f.is_file() or f.is_symlink(),rel)
        f.unlink();removed.append(rel)
        del inv[owner[rel]][rel]
    # The Halium base package already owns this exact file. Requiring the
    # path preserves it across a board-only rollback and avoids dual ownership.
    shared='/usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc'
    check(owner[shared]=='adaptation-marble-halium-official-std',shared)
    check(digest(n/shared[1:])=='71053a59906dfd3a71613e29173134573a96e2b800876bb788ea82a7cfa74110',shared)
    drop(shared)
    for path in list(owner):
        if '/marble-halium-development.target.wants/' in path and str('missing|'+path+'\n') in Path('current.log').read_text():
            check((n/path[1:]).is_symlink(),path);drop(path)
        if path.startswith('/lib/modules/7.2.8/extra/') and path.endswith('.ko'):
            check(name(path) in mods,path);drop(path)
    for p in files:
        rel=p.relative_to(C)
        check('/'+str(rel) in owner and not (n/rel).is_symlink(),rel)
        shutil.copyfile(p,n/rel)
    for p in Path('observed').rglob('*'):
        if p.is_file():
            rel=p.relative_to('observed');check('/'+str(rel) in owner,rel)
            shutil.copyfile(p,n/rel)
    # Keep the installed policy for the config-only double tap toggle.
    check((n/'etc/sysconfig/marble-dt2w').read_bytes()==b'enabled\n','dt2w drift')
    # Device configuration written by ofono must never be harvested.
    # Preserve its expected permissions on the packaged generic template.
    f='/var/lib/ofono/provisioning'
    inv[owner[f]][f].update(user='radio',group='radio',mode='100600')
    for f in list(owner):
        if not f.endswith('.ko') or f in removed:continue
        k=name(f)
        if k=='nf_nat':
            check('kernel/net/netfilter/nf_nat.ko' in (K/'modules.builtin').read_text().splitlines(),k)
            drop(f)
        else:
            p=n/f[1:]
            if digest(p)!=digest(mods[k]):shutil.copyfile(mods[k],p)
    if FIX_DEFAULTS:
        # Append exactly two owned lines. Refuse a non-text baseline instead
        # of silently introducing an extra newline on every install/erase.
        helper=n/'usr/libexec/marble-cover-alpha/sailjail-base'
        check(digest(helper)=='515dbd0a6637d2bdb62808829c21a36f723874b87043562eb0116b5fc861fdc1',helper)
        before=helper.read_text()
        line=next(l for l in before.splitlines() if '{ cat "$base";' in l)
        updated=line.replace(r"'\n%s",r"'%s")
        check(updated!=line,line)
        guard='        [ -z "$(tail -c 1 "$base")" ] || exit 2'
        helper.write_text(before.replace(line,guard+'\n'+updated))
        subprocess.run(['sh','-n',helper],check=True)
    rules=0; guards=0
    for p in (n/'usr/libexec').rglob('*'):
        if not p.is_file() or p.is_symlink():continue
        s=p.read_bytes()
        if b'\x00' in s or b'7.2.8' not in s:continue
        s=s.decode()
        if 'uname -r' in s:guards+=1
        s,k=re.subn('7[.]2[.]8(?!-marble-'+ABI+')',V,s)
        if k:p.write_text(s);rules+=k
        subprocess.run(['sh','-n',p],check=True)
    radio=Path('usr/share/marble-halium/physical-radio')
    archives={}
    for kind in ('typec','wlan'):
        target=radio/(kind+'.tar.gz')
        archives[kind]=repack(S/target,n/target,mods,kind)
    h=n/'etc/hw-release'
    h.write_text(h.read_text().replace('7.2.8)',V+')'))
    # The package and runtime HWC copies refer to the same assets.
    g=Path('var/lib/marble-halium/hwc2/assets/hwc2-hardware.sha256')
    shutil.copyfile(n/'usr/share/marble-halium/graphics/hwc2-hardware.sha256',n/g)
    radio_hashes=n/radio/'SHA256SUMS'
    rec=radio_hashes.read_text().splitlines()
    radio_hashes.write_text(''.join(digest(radio_hashes.parent/l[66:])+'  '+l[66:]+'\n' for l in rec))
    # Recompute hashes transitively for live package manifests and loaders.
    # Only change a digest if all historical copies have a single target.
    patched=[]
    for iteration in range(10):
        hashes=collections.defaultdict(set)
        for f in owner:
            if f in removed:continue
            old=S/f[1:];dest=n/f[1:]
            if old.is_file() and not old.is_symlink():hashes[digest(old)].add(digest(dest))
        changed=False
        for f in owner:
            if f in removed:continue
            dest=n/f[1:]
            if not dest.is_file() or dest.is_symlink() or dest.stat().st_size>512000:continue
            s=dest.read_bytes()
            if b'\x00' in s:continue
            def sub(match):
                orig=match.group(0).decode()
                if orig in hashes and len(hashes[orig])==1:return next(iter(hashes[orig])).encode()
                return match.group(0)
            new=re.sub(rb'\b[0-9a-f]{64}\b',sub,s)
            if new!=s:
                dest.write_bytes(new);changed=True;patched.append(f)
        if not changed:break
    else:raise ValueError('recursive digest references')
    changed=[];counts=collections.Counter()
    for pkg,rows in inv.items():
        for path,info in rows.items():
            p=n/path[1:]
            if p.is_symlink():check(os.readlink(p)==info['link'],path);continue
            if p.is_dir():continue
            h=digest(p)
            if info['hash']!=h:changed.append(path)
            if path.endswith('.ko'):
                check(h==digest(mods[name(path)]),path)
                counts['loose_modules']+=1
            if path.endswith('SHA256SUMS') or path.endswith('.sha256'):
                for line in p.read_text().splitlines():
                    if not line.endswith('.ko'):continue
                    h0,ref=line.split()
                    check(h0==digest(mods[name(ref)]),[path,ref])
                    counts['module_references']+=1
    check(len([v for v in removed if '/marble-halium-development.target.wants/' in v])==8,removed)
    check(guards==45,guards)
    check(counts['loose_modules']==103,counts)
    print('stage',counts,guards,rules)
    out=dict(guards=guards,newly_found=rules,removed=removed,counts=counts,extra_digest_edges=patched,
             changed_files=changed,removed_appledouble=len(debris),nested=archives)
    Path('owners.json').write_text(json.dumps(inv,indent=1,sort_keys=True)+'\n')
    Path('payload.json').write_text(json.dumps(out,indent=2,sort_keys=True)+'\n')
if __name__=='__main__':
    check(not N.exists(),'staged already exists')
    with tempfile.TemporaryDirectory(dir='.') as w:
        root=Path(w)/'tree'
        execute(root)
        root.rename(N)
