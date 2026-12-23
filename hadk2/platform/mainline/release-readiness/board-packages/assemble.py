#!/usr/bin/env python3
"""Create a local-only deterministic trial archive. Never publish vendor files."""
from pathlib import Path
import hashlib, io, json, os, re, sys, tarfile
from prepare import ABI,FIX_DEFAULTS,check,sha,digest
here=Path(__file__).resolve().parent
base='droid-config-halium-marble'
kernel='kernel-adaptation-halium-marble-'+ABI+'-7.2.8-1.aarch64.rpm'
pins={
 'hadk1':('pin.sha256','1ac78f9e921a27757ff99c879dc89972632134fb9d83df1dc12a6abe81e95fa3','b732c681cc6e8a81ff3269460d9ba21f572d52960975697da47177d0ea12420a'),
 'hadk2':('power.sha256','fee4639d930a0382e6e7b4f3e6bad6311b14868f514c47e684d4e8964e148dad','601d799c0bccf9fb4cfa78767db156ac47217403b05aac33e9829b798de71167')
}
def make(d,k,round_name,repeat):
    os.umask(0o077)
    members={}
    def put(path,b):
        check(re.fullmatch(r'[a-zA-Z0-9./_@+-]+',path) and not path.startswith('/') and '..' not in path,path)
        check(path not in members,path)
        members[path]=b
    kernel_dir=Path(sys.argv[5]) if ABI=='hadk2' else k
    result=kernel_dir/'board' if ABI=='hadk2' else d
    manifest,board_digest,kernel_digest=pins[ABI]
    if FIX_DEFAULTS:
        result=Path(sys.argv[6])/'board'
        manifest='display.sha256'
        board_digest='b640bc5114340355e73322389d2ccf6192a7716b96c3392dce3d9f76ca423b11'
    build=result/round_name
    check((result/repeat/'packages.json').read_bytes()==(build/'packages.json').read_bytes(),'build mismatch')
    for l in (here/manifest).read_text().splitlines():
        h,path=l.split('  ')
        folder=result if path in ('owners.json','payload.json') else d
        if path=='display-posttrans.sh':folder=here
        check(digest(folder/path)==h,path)
    check(digest(build/'packages.json')==board_digest,'rebuild metadata')
    old=json.loads((d/'inputs.json').read_text())
    new=json.loads((build/'packages.json').read_text())
    check(set(old)|{base}==set(new) and len(old)==40,'packages')
    for which,records,folder in [('old',old,d),('board',new,build)]:
        for n,rec in sorted(records.items()):
            sub='base' if n==base else which
            p=folder/('inputs' if sub=='old' else sub)/(rec['nevra']+'.rpm')
            check(digest(p)==rec['sha256'],n)
            put(sub+'/'+p.name,p.read_bytes())
    put('kernel/'+kernel,(kernel_dir/'packaging'/kernel).read_bytes())
    check(sha(members['kernel/'+kernel])==kernel_digest,'kernel')
    if FIX_DEFAULTS:
        folder=Path(sys.argv[7])
        check(digest(folder/'hybris-trial.tar')=='1a6da14fc3fe3757d2b01a533d312c2a4e4bcdd55b299cc251ed0aa4276150af','hybris')
        with tarfile.open(folder/'hybris-trial.tar') as tar:
            for item in tar:
                if item.name.endswith('.rpm') or item.name in ('new-versions','old-headers'):
                    put('hybris/'+item.name,tar.extractfile(item).read())
        check(len([k for k in members if k.startswith('hybris/')])==14,'hybris inputs')
    meta=json.loads((here.parent/'kernel/rebuild/loader-index.json').read_text())
    remove=[];static=[];deltas=[]
    for l in (d/'current.log').read_text().splitlines():
        if not l.startswith('delta|'):continue
        _,pkg,delta,path=l.split('|')
        check(pkg in old and path.startswith('/') and '..' not in path,l)
        if delta=='missing':
            check(path.startswith('/usr/lib/systemd/system/marble-halium-development.target.wants/'),path)
            remove.append(path);continue
        if path=='/var/lib/ofono/provisioning':
            check(delta=='.M...UG..',l);continue # no copies of user settings
        check(path.startswith(('/usr/share/marble-halium/','/usr/libexec/marble-halium-modem/','/etc/sysconfig/marble-dt2w')),path)
        if path in meta:
            src=k/'old-root'/path[1:];mode=meta[path]['mode']
            check(digest(src)==meta[path]['sha256'],path)
        else:
            src=d/'observed'/path[1:]
            mode='755' if path.endswith('phone-vibrator-probe.sh') else '644'
        put('overlay'+path,src.read_bytes());static.append(digest(src)+'  '+path)
        deltas.append(mode+' '+path)
    check(len(remove)==8 and len(static)==10,'live deltas')
    for f,lines in [('absent',remove),('static.sha256',static),('modes',deltas),
         ('old-headers',[n+' '+v['header'] for n,v in sorted(old.items())]),
         ('board-versions',sorted(v['nevra'] for n,v in new.items() if n!=base))]:
        put(f,('\n'.join(lines)+'\n').encode())
    put('SHA256SUMS',''.join(sha(v)+'  '+n+'\n' for n,v in sorted(members.items())).encode())
    out=result/'private-trial.tar'
    with tarfile.open(out,'w',format=tarfile.USTAR_FORMAT) as f:
        for n,b in sorted(members.items()):
            e=tarfile.TarInfo(n);e.size=len(b);e.mode=0o600;e.mtime=1796083200
            f.addfile(e,io.BytesIO(b))
    (result/'trial.sha256').write_text(digest(out)+'  '+out.name+'\n')
    (result/'trial-manifest.sha256').write_bytes(members['SHA256SUMS'])
    print('trial_archive=verified|rpms='+str(sum(n.endswith('.rpm') for n in members))+'|static_deltas=10|omitted_links=8|sha256='+digest(out))
if __name__=='__main__':make(Path(sys.argv[1]),Path(sys.argv[2]),sys.argv[3],sys.argv[4])
