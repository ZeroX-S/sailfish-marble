#!/usr/bin/env python3
"""Private RPM transition 9 -> 10 -> 9 -> reference. No running-system install."""
import sys,os,subprocess,json,shlex,re,time,io,fcntl,tarfile
from pathlib import Path
here=Path(__file__).resolve().parent
trial=here.parents[1]/'trial'
sys.path.insert(0,str(trial))
import db,derive,material
from material import sha,checked,need
V9=material.POLICY
V10='e998c19d07358c5dffc91b8388065e1e684573143413fbd7d180c2e4bf318dd3'
RELEASE='adaptation-marble-init-policy-0.1-1.hadk2.9.aarch64'
OLD='00873763aa7a0df39ec6e035c813dcc2fb1f0ceb'
NEW='f8c1d43a0075f52c2e2573438ec1794a1eea523b'
QT='qt5-qtsensors-plugin-sensorfw'
INITIAL='4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3'
LAST='54d65b6a3caea6884d966c989b9713c8ba9f5d3db40b0644467c538a0f2029a3'
ID='/etc/marble-trial10'
def edit(s,old,new):
    need(s.count(old)==1,old)
    return s.replace(old,new)
def membership(d):
    source=d.parent/'init-runtime-20261219/joint1'
    text=checked(source/'mobile.sha256',material.BIND)
    version=checked(source/'board-versions','35b1760b9c94791ba7b925947a872c2ee350b3bda946dddc32863ad7048325c7')
    records={k:v for v,k in (ln.split() for ln in text.decode().splitlines())}
    need(records.pop('board/'+RELEASE+'.rpm')==V9,'predecessor')
    name=RELEASE.replace('hadk2.9','hadk2.10')
    records['board/'+name+'.rpm']=V10
    version=edit(version,RELEASE.encode(),name.encode())
    records['board-versions']=sha(version)
    need(version==db.lines(k[6:-4] for k in records if k.startswith('board/')),'new inventory')
    need(sum(k.startswith(('board/','kernel/','hybris/new/')) for k in records)==49,'package count')
    sums=''.join(h+'  '+k+'\n' for k,h in sorted(records.items())).encode()
    return {'mobile.sha256':sums,'board-versions':version}
def control(d):
    p=d.parent/'paired-trial-20261219'
    table=material.payload(p)
    raw=checked(d/'pack1/policy.rpm',V10)
    need(checked(d/'pack2/policy.rpm',V10)==raw,'reproducible')
    next_files=material.rpm(raw,lambda _:True)
    need(len(next_files)==58 and set(next_files)<=table.keys(),'same files')
    diff={k for k,v in next_files.items() if v!=table[k]}
    need(len(diff)==7 and all(k.startswith(('/usr/libexec/marble-policy-launch/','/usr/share/marble-init-policy/')) for k in diff),sorted(diff))
    table.update(next_files)
    meta=membership(d)
    digest=sha(meta['mobile.sha256'])
    table.pop(material.IDENTITY)
    table[ID]=(0o644,f'marble=trial10\ninputs={digest}\npolicy={V10}\naudio=11\n'.encode())
    table['/etc/fstab']=(0o644,edit(table['/etc/fstab'][1],b'trial 9.',b'trial 10.'))
    guard=edit(derive.guard(p,table),'source/marble-trial9','source/marble-trial10')
    spec=material.manifest(p,table)
    spec.update(parts_sha256=digest,policy_rpm=V10,changed_policy_files=sorted(diff),profile=10)
    init=edit(derive.render(p,table),b'source/marble-trial9',b'source/marble-trial10')
    init=edit(init,b'trial=9|storage=',b'trial=10|storage=')
    need(init.count(guard.encode())==1 and b'marble-trial9' not in init,'derived init')
    subprocess.run(['sh','-n'],input=init,check=True)
    meta.update({'guard':guard.encode(),'init':init,'manifest.json':(json.dumps(spec,indent=2,sort_keys=True)+'\n').encode()})
    return table,meta
def recipe(d):
    need(os.getuid()!=0 and d.name=='halium-loops-20261219' and d.stat().st_mode&0o077==0,'workspace')
    p=d.parent/'paired-trial-20261219'
    checked(trial/'db.py','4fa9b7b1b49128b5053376367fdadbea943d167871b1e0556ced2ade4bc64580')
    packages,b=db.payloads(p)
    table,meta=control(d)
    b.pop('SHA256SUMS')
    # Start from the observed 799 headers. The only changes outside board
    # packages are the six libhybris RPMs and the Qt sensor plugin.
    current=checked(d/'host-pkgs-20261220-040644.log','4fcd0d4d87c8eeabae097b9aaedb314ec6b20e81d1041b1be514ee96b65c7546').decode()
    rows=current.splitlines()
    need(rows[1]==LAST+'  -' and rows[-2]=='entries=799','headers')
    key=lambda line:line.split('\t')[0]
    names={key(line) for line in rows[3:-2]}
    live=[x for x in b['live.tsv'].decode().splitlines() if key(x) not in names]+rows[3:-2]
    b['live.tsv']=db.lines(live)
    need(sha(b['live.tsv'])+'  -'==rows[2] and len(live)==799,'live delta')
    full=b['trial.tsv'].decode().splitlines()
    ref,=[x for x in full if key(x)==QT]
    pre={'adaptation-marble-sensorfw-als','adaptation-marble-sensor-inventory'}
    b['preqt.tsv']=db.lines(x for x in live if key(x) not in pre)
    b['qtreset.tsv']=db.lines([x for x in live if key(x) not in pre|{QT}]+[ref])
    inv=json.loads(checked(p/'clean-inputs/inventory.json','72c35227ef5596e251d1680b05168557803634787c9a60f83818dedd6c18881d'))
    qt,=[r for r in inv['assembly'] if r['name']==QT]
    q=d.parent/qt['relative']
    checked(q,qt['sha256'])
    packages.update({'next/policy.rpm':(d/'pack1/policy.rpm',V10),'reset/qt.rpm':(q,qt['sha256'])})
    remove={key(x) for x in live if key(x).startswith('adaptation-marble-')}|{'droid-config-halium-marble','harbour-audio-diagnostic'}
    b['remove.names']=db.lines(remove-pre)
    stripped=[x for x in b['qtreset.tsv'].decode().splitlines() if key(x) not in remove]
    need(len(stripped)==753 and len(remove)==46,'reference coverage')
    skip=lambda x:key(x).startswith('libhybris')
    need([x for x in sorted(stripped) if not skip(x)]==[x for x in b['stripped.tsv'].decode().splitlines() if not skip(x)],'unchanged base')
    b['stripped.tsv']=db.lines(stripped)
    b['next.tsv']=edit(b['trial.tsv'],b'1.hadk2.9\t'+OLD.encode(),b'1.hadk2.10\t'+NEW.encode())
    gen={material.HOLD,'/etc/fstab',ID}
    b['next-control.sha256']=db.lines(sha(v[1])+'  '+k[1:] for k,v in table.items() if k not in gen)
    for k in gen:b['next-config'+k]=table[k][1]
    b['next-regular']=db.lines(k[1:] for k in gen)
    b['next-guard']=meta['guard']
    b['next-test']=b['stage-test'].replace(b'profile=9',b'profile=10').replace(b'marble-trial9',b'marble-trial10')
    step=b['stage.sh'].decode()
    for k,v in [('$base/lab','$base/next-lab'),('$base/upper','$base/next-upper'),('$base/work','$base/next-work'),
        ('cp guard stage-test "$r/"','cp next-guard "$r/guard"\ncp next-test "$r/stage-test"'),
        ('$base/pkg/config/','$base/pkg/next-config/'),('$base/pkg/regular','$base/pkg/next-regular'),('marble-trial9','marble-trial10')]:
        need(k in step,k);step=step.replace(k,v)
    b['next-stage.sh']=step.encode()
    dig={k:h for k,(f,h) in packages.items()}
    dig.update({k:sha(v) for k,v in b.items()})
    b['SHA256SUMS']=''.join(h+'  '+k+'\n' for k,h in sorted(dig.items())).encode()
    script=checked(trial/'db-private.sh','f141bba83bae7ce7facab0b4f4018c2a5582986e05446e0fe2162a436830476e').decode()
    script=edit(script,'FILES_PIN',sha(b['SHA256SUMS']))
    script=edit(script,'|wc -l)" = 60','|wc -l)" = 62')
    script=edit(script,'remove.names)" -eq 42','remove.names)" -eq 44')
    script=edit(script,'capture live\n','''capture live
rc=0
db -U --test --oldpackage reset/qt.rpm >"$w/denied" 2>&1 ||rc=$?
[ "$rc" -gt 0 ] && grep -Fq 'qt5-qtsensors-plugin-sensorfw = 5.6.3+git4-1.6.6.jolla.marble1 is needed by (installed) adaptation-marble-sensorfw-als-0.15.3-4.aarch64' "$w/denied" || exit 25
echo "single_qt_downgrade=rejected|dependency=als-4"
capture live
db -e --test adaptation-marble-sensor-inventory adaptation-marble-sensorfw-als
db -e --justdb adaptation-marble-sensor-inventory adaptation-marble-sensorfw-als
capture preqt
db -U --test --oldpackage reset/qt.rpm
db -U --oldpackage reset/qt.rpm
capture qtreset
''')
    script=script.replace('--replacepkgs seed/','--oldpackage --replacepkgs seed/')
    script=edit(script,'cool rollback',(here/'transition.inc').read_text()+'cool rollback')
    need('nodeps' not in script and script.count('--root "$root"')==2 and '--noscripts --notriggers' in script,'private transaction only')
    outer=checked(trial/'db-run.sh','547ddec86f6d61d7d31527affef90c9089eb7b9e4812e370fba4e907b85fdf07').decode()
    outer=edit(outer,INITIAL,LAST)
    cmd=edit(outer,'TRIAL_TRANSACTION',script.rstrip())
    for part in [script.encode(),cmd.encode(),b['next-stage.sh'],b['next-test'],b['next-guard']]:
        subprocess.run(['sh','-n'],input=part,timeout=3,check=True)
    return cmd,packages,b,meta
def main():
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    cmd,pkgs,data,meta=recipe(d)
    if len(sys.argv)==2:
        print('guard',sha(meta['guard']),'init',sha(meta['init']),'shell',sha(cmd.encode()),'package records',len(pkgs))
        for k in ['live','preqt','qtreset','stripped','baseline','trial','next']:print(k,sha(data[k+'.tsv']))
        return 0
    if sys.argv[2:]==['--emit']:
        target=d/'control10';target.mkdir()
        for k,v in meta.items():(target/k).write_bytes(v)
        return 0
    need(len(sys.argv)==5 and sys.argv[2]=='--tmpfs','--tmpfs rpmN binding')
    need(all((d/'control10'/k).read_bytes()==v for k,v in meta.items()),'matching records')
    # Use the pinned, single-threaded sender unchanged.
    old=db.recipe
    try:
        db.recipe=lambda folder:(cmd,pkgs,data)
        return db.stream(d,sys.argv[3],Path(sys.argv[4]))
    finally:db.recipe=old
if __name__=='__main__':sys.exit(main())
