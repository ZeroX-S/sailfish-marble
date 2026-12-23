"""Install the 50 package changes into an isolated ephemeral root only.
All archive data is pinned and sent in one throttled stream. No boot operation."""
from material import *
from compose import CONTROL
import fcntl, shlex, tempfile
from derive import cmdline
from build import tool

def lines(rows):
    return ''.join(s+'\n' for s in sorted(rows)).encode()

def payloads(d):
    w=work(d)
    inv=json.loads(checked(d/'clean-inputs/inventory.json','72c35227ef5596e251d1680b05168557803634787c9a60f83818dedd6c18881d'))
    full=checked(d/'clean-inputs/expected.tsv','97cd80b4f3472403289e933b8a5b0720f423d35c4f21c779928dd755d522012f').decode().splitlines()
    live=checked(w/'integration-20261219/current.tsv','08af9a87c6b459d57308d40cf68dfdcf13f8435c2bf0ad6e5fcd399a5b2d5f59').decode()
    prev='adaptation-marble-dsme-temperature\taarch64\t0\t0.1\t1\t10e017bcaa57913de104a7eafcd8c84771331eb8'
    now='adaptation-marble-dsme-temperature\taarch64\t0\t0.1\t1.current2\t69853de64eb4718c820424c11c37cc44e3dbd58d'
    need(live.count(prev)==1,'rollback header')
    live=live.replace(prev,now).splitlines()
    name=lambda s:s.split('\t')[0]
    keys=[x for x in live if name(x)=='gpg-pubkey']
    remove={name(x) for x in live if x.startswith('adaptation-marble-')}|{'droid-config-halium-marble','harbour-audio-diagnostic'}
    erase={name(x) for x in full if x.startswith(('adaptation-marble-','kernel-adaptation-'))}|{'droid-config-halium-marble'}
    hybris={name(x) for x in full if x.startswith('libhybris')}
    replace={'glibc','systemd','droid-config-halium','jolla-developer-mode'}
    stripped=[x for x in live if name(x) not in remove]
    baseline=[x for x in stripped if name(x) not in replace]+[x for x in full if name(x) in replace]
    need(lines(x for x in baseline if name(x) not in hybris)==lines(x for x in full+keys if name(x) not in erase|hybris),'package drift')
    need(list(map(len,(live,keys,remove,erase,hybris,stripped,baseline,full)))==[795,2,42,44,6,753,753,795],' counts')
    pinned={p:h for h,p in (line.split() for line in checked(w/'init-runtime-20261219/joint1/mobile.sha256',BIND).decode().splitlines())}
    rpm={}
    for row in inv['assembly']:
        n=row['name']
        if n not in erase|hybris|replace:continue
        k='seed' if n in replace else 'change'
        rpm[k+'/'+n+'.rpm']=(w/row['relative'],row['sha256'])
    for k,h in pinned.items():
        if k.startswith('hybris/old/'):rpm['old/'+Path(k).name]=(w/'hybris-full-20261219/stock'/Path(k).name,h)
    need(len(rpm)==60,'payload membership')
    for path,_ in rpm.values():need(path.resolve()==path and path.is_file() and path.stat().st_size<41000000,path)
    spec=json.loads(checked(d/'manifest.json',CONTROL))
    gen={HOLD,'/etc/fstab',IDENTITY}
    data={'control.sha256':lines(v['digest']+'  '+k[1:] for k,v in spec['root_files'].items() if k not in gen),
          'links':lines(k[1:]+' '+v for k,v in spec['links'].items() if not k.endswith('/'+SLOT)),
          'regular':lines(k[1:] for k in gen),'guard':checked(d/'derived/guard','f12b1c9e0b067e19fe04430c2b5f7c875332b9adfd3e054e2802068e4d6277c0'),
          'busybox':checked(w/'early-log-20261219/staged/busybox','52151e7f322f926b64049cdaa1410dc3ea6485525e0624b05813791c219ae933'),
          'cmdline':cmdline(d)+b'\n','bootargs':cmdline(d)+b'\0','stage.sh':(HERE/'db-profile.sh').read_bytes(),
          'live.tsv':lines(live),'stripped.tsv':lines(stripped),'baseline.tsv':lines(baseline),'trial.tsv':lines(full+keys),
          'remove.names':lines(remove),'erase.names':lines(erase),'verify.names':lines(erase|hybris),'old.names':lines(hybris)}
    for k in gen:data['config'+k]=checked(d/('clean-inputs/generated'+k),spec['root_files'][k]['digest'])
    data['stage-test']=(HERE/'stage-test.sh').read_text().replace('ALL_NAMES',' '.join(sorted(k[1:] for k in spec['root_files']))).encode()
    dig={k:h for k,(p,h) in rpm.items()}
    dig.update({k:sha(b) for k,b in data.items()})
    data['SHA256SUMS']=''.join(h+'  '+k+'\n' for k,h in sorted(dig.items())).encode()
    return rpm,data

def recipe(d):
    packages,data=payloads(d)
    body=(HERE/'db-private.sh').read_text().replace('FILES_PIN',sha(data['SHA256SUMS']))
    need('nodeps' not in body and body.count('--root "$root"')==2 and '--noscripts --notriggers' in body,'safety')
    cmd=(HERE/'db-run.sh').read_text().replace('TRIAL_TRANSACTION',body.rstrip())
    for s in (cmd,body,data['stage.sh'].decode(),data['stage-test'].decode()):
        subprocess.run(['sh','-n'],input=s.encode(),check=True)
    return cmd,packages,data

def stream(d,name,binding):
    need(re.fullmatch('rpm[1-9][0-9]*',name),'workspace')
    cmd,packages,data=recipe(d)
    m=tool()
    checked(HERE.parents[1]/'als/events/joint_policy.py','7dbf82c7a3511124e49b533168125a4735640409982775f6f11ca3bf42897879')
    from joint_policy import Sink
    need(Sink.cap==1048576,'pace')
    dest=d/name;dest.mkdir()
    for item in ('SHA256SUMS','stage.sh','stage-test','remove.names','erase.names','verify.names','control.sha256'):
        (dest/item).write_bytes(data[item])
    (dest/'invoke.sh').write_text(cmd)
    args=m.transport(binding)+[shlex.join(['sh','-c',cmd])]
    with Path(m.__file__).open('rb') as lock,(dest/'run.log').open('xb') as log:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        with subprocess.Popen(args,stdin=subprocess.PIPE,stdout=log,stderr=subprocess.STDOUT,bufsize=0) as proc:
            sink=Sink(proc.stdin.fileno())
            try:
                with tarfile.open(mode='w|',fileobj=sink,bufsize=65536,format=tarfile.USTAR_FORMAT) as t:
                    for k in sorted([*packages,*data]):
                        need(not k.startswith('/') and '..' not in k.split('/'),k)
                        entry=tarfile.TarInfo(k);entry.mode=0o600
                        if k in packages:
                            f=packages[k][0]
                            entry.size=f.stat().st_size
                            with f.open('rb') as fp:t.addfile(entry,fp)
                        else:
                            entry.size=len(data[k]);t.addfile(entry,io.BytesIO(data[k]))
                proc.stdin.close()
                elapsed=time.monotonic()-sink.start
                param=dict(bytes=sink.total,sha256=sink.hash.hexdigest(),seconds=round(elapsed,2),limit=sink.cap)
                (dest/'transfer.json').write_text(json.dumps(param,sort_keys=True)+'\n')
                print(param,flush=True)
                rc=proc.wait(timeout=203)
            except BrokenPipeError:rc=proc.wait(timeout=20) or 91
            except BaseException:
                if proc.poll() is None:proc.kill()
                raise
            log.write(('phone_exit='+str(rc)+'\n').encode())
            return rc
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).absolute()
    if sys.argv[1]=='--check':
        s,parts,data=recipe(d)
        print(len(s),len(parts),sum(p.stat().st_size for p,h in parts.values()),sha(data['SHA256SUMS']))
        for k in ['live','stripped','baseline','trial']:print(k,sha(data[k+'.tsv']))
    else:
        need(len(sys.argv)==5 and sys.argv[1]=='--tmpfs','--tmpfs DIR rpmN BINDING')
        sys.exit(stream(d,sys.argv[3],Path(sys.argv[4])))
