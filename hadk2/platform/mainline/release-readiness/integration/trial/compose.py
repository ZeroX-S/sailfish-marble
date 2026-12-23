"""Refresh a clean offline installation recipe. No dependency solver, unpacking
of firmware, installation, VM, VM management, network or phone is used here.
"""
import collections
from material import *
from rpmfiles import read_package

UPDATES = {
    'dsme-temperature': 'power-session-20261219/pack1/hadk2.rpm',
    'init-policy':'init-runtime-20261219/pack1/policy.rpm',
    'sensorfw-als':'sensor-events-20261219/build16/hadk2.rpm',
    'usb-modes':'usb-supply-20261219/trial3/usb_modes.rpm'}
INVENTORY='2a410b71ed446357eeeee205076917ba1e2d128ee8d2fced05cbd87f2d556e56'
CONTROL='cd088ba1f32bd73539b435b675e17dae140f7aeef74a85f2636fc124c72d8dbf'
BASE={'core.lst':'127e43da04a8d30ded41d881d54c28987b37972e3bdba43783f68759d66b0254',
      'extras.lst':'5d36d109cb5c65f02a885b0ff375f1bd115500c591dc87947b21b537f28ae328',
      'board.lst':'a8c487058e64ac9c32c9602ffbe3a3539f95893070d9d4aecdce750e252e5389',
      'expected.tsv':'c37d92b73d1b15f91fb468f4795467ae67cc83b7ec5578e6f3873f19320dc511',
      'SHA256SUMS':'f4425e1b53d0865ca33e8562900d4f9df379f4e9dae067955eb91884135d4f3f'}

def refresh(w):
    old=w/'standalone-20261219'
    catalog=json.loads(checked(old/'inventory.json',INVENTORY))
    index={r['name']:r for r in catalog['assembly']}
    need(len(index)==794 and len(catalog['existing_trust_records'])==2,'empty image source')
    manifests={s:checked(old/s,h) for s,h in BASE.items()}
    board=set(manifests['board.lst'].decode().splitlines())
    joint=checked(w/'init-runtime-20261219/joint1/mobile.sha256',BIND).decode()
    links={p:h for h,p in (s.split() for s in joint.splitlines()) if p.startswith(('board/','kernel/','hybris/new/'))}
    need(len(links)==49,'hardware packages')
    changed={}
    for suffix,rel in UPDATES.items():
        name='adaptation-marble-'+suffix
        key,=[k for k in links if k.startswith('board/'+name+'-')]
        raw=checked(w/rel,links[key])
        f=io.BytesIO(raw);f.seek(96);sg,_=table(f);f.seek(-f.tell()%8,1)
        tags,header=table(f)
        need(sg(269)==[header] and tags(1000)==[name] and tags(1022)==['aarch64'],'header')
        v,r=tags(1001)[0],tags(1002)[0]
        need(key=='board/'+name+'-'+v+'-'+r+'.aarch64.rpm' and not tags(1003,[0])[0],'version')
        prior=index.get(name)
        if prior:
            need(prior['group']=='private-board' and prior['version']==v and prior['release']!=r,'old release')
            board.remove(prior['sha256']+'.rpm')
        else:need(suffix=='init-policy' and sha(raw)==POLICY,'only addition')
        board.add(sha(raw)+'.rpm')
        changed[name]=[prior['release'] if prior else None,r]
        index[name]=dict(name=name,arch='aarch64',version=v,release=r,epoch='0',bytes=len(raw),
                         group='private-board',relative=rel,sha256=sha(raw),header=header)
    entries=sorted(index.values(),key=lambda x:x['name'])
    digests={r['sha256'] for r in entries}
    need(len(entries)==len(digests)==795 and len(board)==43 and set(links.values())<=digests,'assembly delta')
    need('harbour-audio-diagnostic' not in index and index['adaptation-marble-native-aw88263s']['release']=='11.hadk2.2','audio')
    need(index['droid-config-halium-marble']['release']=='5.recovered1','configuration')
    current=checked(w/'integration-20261219/current.tsv','08af9a87c6b459d57308d40cf68dfdcf13f8435c2bf0ad6e5fcd399a5b2d5f59').decode().splitlines()
    live=collections.Counter(s.split('\t')[0] for s in current)
    need(live['gpg-pubkey']==2 and live['harbour-audio-diagnostic']==1,'device-specific application')
    need(set(live)-index.keys()=={'gpg-pubkey','harbour-audio-diagnostic'},'unexpected device application')
    need(index.keys()-set(live)=={'adaptation-marble-init-policy','adaptation-marble-usb-modes','kernel-adaptation-halium-marble-hadk2'},'new packages')
    staged=dict(manifests)
    staged['board.lst']=''.join(k+'\n' for k in sorted(board)).encode()
    staged['SHA256SUMS']=''.join(r['sha256']+'  data/'+r['sha256']+'.rpm\n' for r in entries).encode()
    # Compare the exact C-locale sorted lines the Linux rpmdb would produce.
    staged['expected.tsv']=''.join(sorted('\t'.join(r[k] for k in ('name','arch','epoch','version','release','header'))+'\n' for r in entries)).encode()
    stages=[staged[g+'.lst'].decode().splitlines() for g in ('core','extras','board')]
    need([len(v) for v in stages]==[720,32,43] and set(sum(stages,[]))=={h+'.rpm' for h in digests},'stage inputs')
    script=checked(HERE.parent/'standalone/install.sh','85f9e031f911048586fc009cca072246f6b41236e6e01fa949b5bc0fde67dcb8')
    for k,v in staged.items():
        marker=BASE[k].encode()+b'  '+k.encode()
        need(script.count(marker)==1,k)
        script=script.replace(marker,sha(v).encode()+b'  '+k.encode())
    for a,b in [(b'-eq 796 ]',b'-eq 797 ]'),(b'packages=794|',b'packages=795|'),
                (b'export LC_ALL=C', b'export LC_ALL=C OMP_NUM_THREADS=1 ZSTD_NBTHREADS=1 MAKEFLAGS=-j1')]:
        need(script.count(a)==1,'installer change')
        script=script.replace(a,b)
    subprocess.run(['bash','-n'],input=script,check=True)
    staged['install.sh']=script
    staged['inventory.json']=(json.dumps(dict(catalog,assembly=entries),indent=2,sort_keys=True)+'\n').encode()
    return entries,staged,changed

def survey(d):
    w=work(d)
    records,inputs,changed=refresh(w)
    controls=json.loads(checked(d/'manifest.json',CONTROL))
    tracked=controls['root_files']
    conflicts=[]
    bypath=collections.defaultdict(list)
    count=total=regular=blocks=0
    for ix,row in enumerate(records):
        t=read_package(w,row)
        total+=t(1009)[0]
        for (path,mode,target,h,flags),length in zip(files(t),t(1028),strict=True):
            count+=1
            if flags&64:continue
            bypath[path].append((row['name'],mode,target,h))
            if stat.S_ISREG(mode):
                regular+=1
                blocks+=(length+4095)//4096
        if ix%65==0:time.sleep(.06)
    generated={'/etc/fstab',IDENTITY,HOLD}
    need(tracked.keys()-bypath.keys()==generated,'unguarded package input')
    for path in sorted(tracked.keys()-generated):
        own,=bypath[path]
        need(own[1]==(stat.S_IFREG|int(tracked[path]['mode'],8)) and own[3]==tracked[path]['digest'],path)
    # Ensure the test view did not hide any other shipped overrides.
    override=re.compile(r'^/(?:etc/systemd/system(?:[.]control)?|usr/(?:local/)?lib/systemd/system)/(?:service|(?:marble-|marble-ab-|marble-ab-mark-|marble-ab-mark-successful|marble-ir|droid-|droid-hal-|droid-hal-init)[.]service)[.]d/[^/]+[.]conf$')
    single={SLOT,HAL,'home.mount','home.automount'}
    for path in sorted(bypath):
        if path in tracked:continue
        if override.match(path) or any(path==prefix+unit for prefix in (ETC,LIB,'/usr/local/lib/systemd/system/','/etc/systemd/system.control/') for unit in single):
            conflicts.append(path)
    need(not conflicts,conflicts)
    for path,target in controls['links'].items():
        if path==ETC+'graphical.target.wants/'+SLOT:
            own,=bypath[path];need(stat.S_ISLNK(own[1]) and own[2]==target,path)
        else:need(path not in bypath,'occupied '+path)
    need(len(controls['links'])==15,'links')
    for item in ('/etc/fstab',IDENTITY,HOLD):
        inputs['generated'+item]=payload_extra(item,d)
    for name in ('lib/modules/7.2.8-marble-hadk2/modules.dep','usr/lib/systemd/systemd'):
        need('/'+name in bypath,name)
    return inputs,dict(clean_rpms=len(records),update=changed,public_key_records=2,expected_headers=797,
        private_device_test_headers=798,excluded_local_app='harbour-audio-diagnostic',
        device_configuration='5.recovered1',board_components=49,stage_sizes=[720,32,43],
        header_file_rows=count,regular_records=regular,declared_bytes=total,regular_4k_rounded=blocks*4096,
        control_rpm_files=83,generated_files=sorted(generated),additional_unit_overrides=conflicts,
        owned_links=1,profile_links=14,full_candidate_root_created=False,transaction_run=False,
        inputs={name:sha(v) for name,v in sorted(inputs.items())})

def payload_extra(name,d):
    b={HOLD:b'[Unit]\nConditionPathExists=!/\n',
        '/etc/fstab':b'# Marble volatile trial 9. Root is already mounted. No other volumes.\n',
        IDENTITY:f'marble=trial9\ninputs={BIND}\npolicy={POLICY}\naudio=11\n'.encode()}[name]
    need(sha(b)==json.loads(checked(d/'manifest.json',CONTROL))['root_files'][name]['digest'],name)
    return b

def create(d,write=False):
    inputs,report=survey(d)
    out=d/'clean-inputs'
    if write:out.mkdir()
    for k,b in inputs.items():
        path=out/k
        if write:
            path.parent.mkdir(parents=True,exist_ok=True)
            with path.open('xb') as f:f.write(b)
        need(checked(path,sha(b))==b,k)
    return report
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==3 and sys.argv[1] in ('--prepare','--check'),'--prepare or --check DIR')
    print(json.dumps(create(Path(sys.argv[2]).absolute(),sys.argv[1]=='--prepare'),sort_keys=True,indent=2))
