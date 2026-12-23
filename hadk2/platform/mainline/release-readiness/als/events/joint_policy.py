#!/usr/bin/env python3
"""Stream a bounded revision-6 transaction into disposable phone RAM.

--prepare only checks local headers and emits two manifests plus a recipe.
--run performs a single pinned session. No staging archive on the Mac.
"""
from pathlib import Path
from headers import digest,check
from integration import manifest,NEW as OLD,EXPECTED as PREVIOUS
from policy import sha,CANDIDATE,here
from policy_trial import RPM,MCE,DROP,CONF,replace,verify_files
import fcntl,io,sys,os,json,subprocess,shlex,tarfile,select,time,hashlib
BASE='board/adaptation-marble-sensorfw-als-0.15.3-'
NEW=BASE+'3.hadk2.6.aarch64.rpm'
def metadata(d):
    parent=d/'integration'
    check(digest(parent/'mobile.sha256')=='6c5824673331d2732740839ec23606d5e6cac357f2237f477e5ad525b1a52d12','previous record')
    rows={line[66:]:line[:64] for line in (parent/'mobile.sha256').read_text().splitlines()}
    archive=parent/'mobile.tar'
    with tarfile.open(archive,'r:') as src:
        members={f.name:f for f in src}
        check(len(src.members)==len(members)==113 and set(members)==set(rows)|{'SHA256SUMS'},'prior archive')
        check(all(f.isfile() and '..' not in Path(k).parts and not k.startswith('/') for k,f in members.items()),'plain inputs')
        names=src.extractfile('board-versions').read()
    check(sha(names)==rows['board-versions'] and rows.pop(OLD)==PREVIOUS and NEW not in rows,'previous package')
    check(names.decode().splitlines()==sorted(k[6:-4] for k in list(rows)+[OLD] if k.startswith('board/')),'version table')
    rows[NEW]=RPM['hadk2.rpm']
    version=('\n'.join(sorted(k[6:-4] for k in rows if k.startswith('board/')))+'\n').encode()
    rows['board-versions']=sha(version)
    check(sum(k.endswith('.rpm') for k in rows)==95 and sum(k.startswith(('board/','kernel/','hybris/new/')) for k in rows)==48,'package count')
    return rows,version
def recipe(d,rows):
    original=d/'integration/run.sh'
    check(digest(original)=='5edd7ab3914d51e91bd5b54400efa27f90ae3edc8171770ee8eb8b42dedbc22e','old recipe')
    s=original.read_text()
    # Verify every regular file against a pinned manifest in the private view.
    # No caller-supplied filenames or archive headers reach the receiver.
    s=s[s.index('abi=hadk2'):]
    s=replace(s,'w=$(mktemp -d /run/marble-board.XXXXXXXX)','w=$(mktemp -d "$TMPDIR/marble-board.XXXXXXXX")')
    s=replace(s,'tar -xf "$PROBE"', '''tar -xf -
echo 'MANIFEST  SHA256SUMS' |sha256sum -c -
[ "$(find . -type f|wc -l)" = 113 ]
[ -z "$(find . -type l -print -quit)" ]
cooldown unpacked'''.replace('MANIFEST',sha(manifest(rows))))
    check('$PROBE' not in s,'old transfer')
    s=replace(s,'82455ddff7c1f2afc98af7e48ee790a7fb79aa4a','90817fb811496a426817bee7397a2fdc25f89bed')
    s=replace(s,"<<'PAIR'\n","<<'PAIR'\n"+CANDIDATE+'  '+MCE[1:]+'\n'+CONF+'  '+DROP[1:]+'\n')
    s=replace(s,'verify_board(){','verify_board(){\n cooldown installed\n policy_precheck')
    for label,line in [('checked','rpm -K --nosignature old/'),('clone','clone upgrade'),('upgrade','db -U board/*.rpm kernel/*.rpm $hyb_new'),
                       ('downgrade','db -U --oldpackage old/'),('erase_kernel','db -e "$kernel"\nmatch_headers'),
                       ('base','clone clean'),('clean','db -U board/*.rpm kernel/*.rpm base/*.rpm $hyb_new'),
                       ('erase_all','db -e $names "$conf" "$kernel" "$usb"'),('completed','snapshot afterclean')]:
        s=replace(s,line,'cooldown '+label+'\n'+line)
    s=replace(s,'  -i|-U|-e) set -- "$@" --noscripts --notriggers;;','  -i|-U|-e) sleep 0.5;set -- "$@" --noscripts --notriggers;;')
    s=replace(s,'echo after_clean_erase=$(db -qa|wc -l)','echo "after_clean_erase=$(db -qa|wc -l)"')
    s=replace(s,'snapshot restored','[ ! -e "$root'+MCE+'" ] && [ ! -e "$root'+DROP+'" ] ||exit 67\nsnapshot restored')
    s=replace(s,'snapshot afterclean','[ ! -e "$root'+MCE+'" ] && [ ! -e "$root'+DROP+'" ] ||exit 68\nsnapshot afterclean')
    full=(here/'quiet-transaction.sh').read_text()+(here/'policy-precheck.sh').read_text()+s
    command=replace((here/'quiet-launch.sh').read_text(),'RECIPE_PLACEHOLDER',full)
    for body in (full,command):subprocess.run(['sh','-n'],input=body,text=True,check=True,timeout=3)
    return command
def files(d):
    rows,version=metadata(d)
    command=recipe(d,rows)
    return {'run.sh':command.encode(),'mobile.sha256':manifest(rows),'board-versions':version}
class Sink:
    cap=1048576
    def __init__(self,fd):
        self.fd=fd;os.set_blocking(fd,False)
        self.start=time.monotonic();self.total=0;self.hash=hashlib.sha256()
    def write(self,data):
        self.hash.update(data)
        view=memoryview(data)
        while view:
            check(time.monotonic()-self.start<218,'transfer timeout')
            if not select.select([],[self.fd],[],1)[1]:continue
            try:n=os.write(self.fd,view[:65536])
            except BlockingIOError:continue
            view=view[n:]
            self.total+=n
            if self.total%(32*1024*1024)<n:print('sent_mib='+str(self.total>>20),flush=True)
            time.sleep(n/self.cap)
        return len(data)
def transfer(d,process,folder):
    rows,version=metadata(d)
    replacement={NEW:verify_files(d)['hadk2.rpm'],'board-versions':version,'SHA256SUMS':manifest(rows)}
    sink=Sink(process.stdin.fileno())
    with tarfile.open(d/'integration/mobile.tar','r:') as src,tarfile.open(mode='w|',fileobj=sink,bufsize=65536,format=tarfile.USTAR_FORMAT) as out:
        for key in sorted([*rows,'SHA256SUMS']):
            info=tarfile.TarInfo(key);info.mode=0o600;info.mtime=1796083200
            if key in replacement:
                info.size=len(replacement[key]);out.addfile(info,io.BytesIO(replacement[key]))
            else:
                entry=src.getmember(key)
                check(entry.isfile() and entry.size<80*1024*1024,key)
                info.size=entry.size;out.addfile(info,src.extractfile(entry))
    process.stdin.close()
    seconds=time.monotonic()-sink.start
    check(sink.total/seconds<=sink.cap,'transfer rate')
    receipt=dict(bytes=sink.total,elapsed=round(seconds,2),limit=sink.cap,sha256=sink.hash.hexdigest())
    (folder/'sent.json').write_text(json.dumps(receipt,sort_keys=True)+'\n')
    print(receipt,flush=True)
def run(d,folder,binding):
    config=json.loads(binding.read_text())
    check(config['peer']=='192.168.3.103' and config['boot_id']=='717ffe79-92d6-44ea-80ed-e52a7fd3abc7','binding')
    for key,val in files(d).items():check((folder/key).read_bytes()==val,key)
    remote=(folder/'run.sh').read_text()
    ssh=['ssh','-T','-i',config['key'],'-o','IdentitiesOnly=yes','-o','BatchMode=yes','-o','StrictHostKeyChecking=yes',
         '-o','UserKnownHostsFile='+config['known_hosts'],'-o','ConnectTimeout=6','-o','ServerAliveInterval=6',
         '-o','ServerAliveCountMax=2','root@'+config['peer'],shlex.join(['sh','-c',remote])]
    with (folder/'run.log').open('xb') as log,subprocess.Popen(ssh,stdin=subprocess.PIPE,stderr=subprocess.STDOUT,stdout=log,bufsize=0) as proc:
        try:
            transfer(d,proc,folder)
            rc=proc.wait(timeout=217)
        except BrokenPipeError:
            rc=proc.wait(timeout=15) or 90
        except BaseException:
            if proc.poll() is None:proc.kill()
            raise
        log.write(('phone_exit='+str(rc)+'\n').encode())
    return rc
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    folder=d/'policy-joint'
    if sys.argv[1]=='--prepare' and len(sys.argv)==3:
        items=files(d)
        folder.mkdir(mode=0o700)
        for name,raw in items.items():
            (folder/name).write_bytes(raw)
            print(name,len(raw),sha(raw))
    elif sys.argv[1]=='--run' and len(sys.argv)==4:
        with (here/'build.py').open('rb') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            sys.exit(run(d,folder,Path(sys.argv[3])))
    else:sys.exit('usage: --prepare DIR or --run DIR BINDING')
