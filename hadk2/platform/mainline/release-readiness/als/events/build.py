#!/usr/bin/env python3
"""Reuse the single-core bounded ARM64 tool view without starting the build VM."""
import runpy,os,base64,hashlib,subprocess,json,tempfile,tarfile,re,sys,shlex,fcntl,time,select
from pathlib import Path
from headers import check,digest
here=Path(__file__).resolve().parent
tools=here.parents[1]/'mtp/power'
names=['als-worker','libmarblealsadaptor-qt5.so','light-reader','libqtsensors_sensorfw.so','libalssensor-qt5.so','current.rpm','hadk2.rpm']
def scripts():
    invoke=tools/'invoke.sh';inside=tools/'inside.sh'
    check(digest(invoke)=='8bc6a58c63667132c6ce771e293ba8482d92defbb2f107007f0344f6380b62e8','runner')
    check(digest(inside)=='f04e05989cd759a523c237caeccf1c46e1835e95b54c184072271d00cdc08cba','isolator')
    body=inside.read_text().split('cp "$t/build/usb_moded" .')[0]
    body+='\n'.join('cp "$t/build/'+label+'" .' for label in names)+'\n'
    ext=invoke.read_text().replace('for file in usb_moded usb_modes.rpm;do','for file in '+' '.join(names)+';do')
    ext=ext.replace('pidof usb_moded','pidof sensorfwd').replace('marble-usbcc.','marble-alscc.')
    body=body.replace('marble-usbcc.','marble-alscc.')
    ext=ext.replace('work=$(mktemp', '''for item in /run/marble-alscc.* /run/marble-usbcc.* /run/marble-als-live.*;do
 [ ! -e "$item" ] ||exit 57
done
for item in gcc cc1 cc1plus g++ ld make rpmbuild ninja;do
 if pidof "$item" >/dev/null;then exit 58;fi
done
[ "$(cat "$temp")" -lt 350 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
work=$(mktemp''')
    ext=ext.replace('rc=0\n"$bb" timeout','''[ "$(cat "$temp")" -lt 350 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2600000 ]
echo "admission=idle|cpu=0|nice=19|bat_deci_c=$(cat "$temp")"
rc=0
"$bb" timeout''').replace('taskset -c 0 nice -n 18','taskset -c 0 nice -n 19')
    ext=ext.replace('timeout -k 3 75 tar','timeout -k 3 112 taskset -c 0 nice -n 19 tar')
    if names==['mce-private']:
        ext=ext.replace('-lt 400000','-lt 900000')
        body=body.replace('cp -R source/.', 'bind_ro usr/libexec/marble-official/mce\ncp -R source/.')
        body=body.replace(' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.25')
    return ext,body
def inputs(d,policy=False):
    rows={}
    old=d.parent/'usb-supply-20261219'
    for path,sha in [(old/'tool-inputs.json','58c3cb78fac30c989677c469ef7d3c173f141665042777feca19e550adc854bb'),
                     (d/'headers.json','58a0efc24df1e3ea79810781a4e6a7b069fd58d02afcb17d684f675a64326e54')]:
        check(digest(path)==sha,'input map')
        for k,rec in json.loads(path.read_text()).items():
            if policy and (path.parent!=old or k.startswith(('elfutils','rpm-build'))):continue
            f=path.parent/('tools' if path.parent==old else 'headers')/rec['file']
            check(f.is_file() and not f.is_symlink() and f.stat().st_size==rec['size'] and digest(f)==rec['sha256'],k)
            rows['tools/'+f.name]=f
    if policy:
        check(len(rows)==18,'C tool count')
        return rows
    check(len(rows)==29,'tool count')
    shared=d.parent.parent/'marble/native-peripherals'
    for root,pin in [('sensorfw','d4a92ec2ece63b583154adb292cb378e443baf45'),('libssc','256552587dfb0653a7cddec6145826533d42b26e')]:
        src=shared/root
        def git(*args):return subprocess.check_output(['git','-C',str(src),*args]).decode().strip()
        check(git('rev-parse','HEAD')==pin and not git('status','--porcelain'),root)
        for n in git('ls-files').splitlines():
            if root=='sensorfw' and n.endswith('.h') and n.startswith(('core/','datatypes/','include/','qt-api/')):
                rows['source/'+n]=src/n
            if root=='libssc' and n in ('src/libssc-sensor-light.h','src/libssc-sensor.h'):
                rows['source/'+Path(n).name]=src/n
    libs=d.parent/'adaptation-rc1-20261218/als/pair'
    check(digest(libs/'ssc.sha256')=='c635c247cf9c7190825457775bbccc598a55e83439381723be83d3c27ffded3a','libraries')
    for ln in (libs/'ssc.sha256').read_text().splitlines():
        h,n=ln.split()
        if n.startswith('lib/'):
            check(digest(libs/n)==h,n)
            rows['source/'+n]=libs/n
    for name in ['marblelight.h','marblelight.cpp','read.cpp','sensor.c']:
        rows['source/'+name]=here/name
    rows['source/light.spec']=here/'light.spec'
    rows['source/95-marble-als.conf']=here.parent/'95-marble-als.conf'
    return rows
def pack_inputs(d):
    from mce_abi import compare
    from prepare import PIN
    binary=compare(d)['candidate']
    old=d.parent/'usb-supply-20261219'
    mapping=old/'tool-inputs.json'
    check(digest(mapping)=='58c3cb78fac30c989677c469ef7d3c173f141665042777feca19e550adc854bb','tools')
    items={}
    for key,rec in json.loads(mapping.read_text()).items():
        if key not in {'rpm-build','rpm-build-libs','elfutils-libelf','elfutils-libs','libgomp'}:continue
        f=old/'tools'/rec['file']
        check(digest(f)==rec['sha256'] and f.stat().st_size==rec['size'],key)
        items['tools/'+f.name]=f
    check(len(items)==5,'packaging inputs')
    for f,h in [(d/'build14/mce-private',binary),
                (here.parent/'95-marble-als.conf','dca82df074c688de4608924c4ce40ec0a6411296f1feab0f0f156f8f13fe40fe'),
                (here/'99-marble-light.conf','ed017cf696473348f484c9fb6e67fdbe26d6c3a33de575b3a5352c01328e604b'),
                (here/'light-policy.spec','20436fa9fc6cce69b6e25a5a6ee9b1d15c659773c3d0867d7d534a44c9799443'),
                *((d/'build8'/k,PIN[k]) for k in ['libalssensor-qt5.so','libqtsensors_sensorfw.so'])]:
        check(digest(f)==h,f)
        items['source/'+f.name]=f
    return items
def send_paced(argv,parts,dest):
    """One SSH stream. Don't stage a full disk archive or hold a large buffer."""
    block=65536
    limit=81000000
    check(sum(f.stat().st_size+1024 for f in parts.values())+10240<limit,'input size')
    started=time.monotonic()
    with tempfile.TemporaryFile(dir=dest) as out,tempfile.TemporaryFile(dir=dest) as err, \
         subprocess.Popen(argv,stdin=subprocess.PIPE,stdout=out,stderr=err,bufsize=0) as proc:
        fd=proc.stdin.fileno()
        os.set_blocking(fd,False)
        class Sink:
            count=0
            def write(self,buf):
                self.count+=len(buf)
                check(self.count<limit,'archive size')
                view=memoryview(buf)
                while view:
                    check(time.monotonic()-started<108,'input timeout')
                    if not select.select([],[fd],[],1)[1]:continue
                    try:n=os.write(fd,view[:block])
                    except BlockingIOError:continue
                    view=view[n:]
                    time.sleep(n/1048576)
                return len(buf)
        sink=Sink()
        try:
            with tarfile.open(fileobj=sink,mode='w|',bufsize=block,format=tarfile.USTAR_FORMAT) as archive:
                for name,f in sorted(parts.items()):
                    check(not f.is_symlink() and f.is_file() and not name.startswith('/') and '..' not in name.split('/'),name)
                    meta=tarfile.TarInfo(name);meta.mode=0o600;meta.size=f.stat().st_size
                    with f.open('rb') as src:archive.addfile(meta,src)
            proc.stdin.close()
            elapsed=time.monotonic()-started
            note=f'archive_bytes={sink.count}|seconds={elapsed:.2f}|rate_limit=1048576'
            (dest/'transfer.log').write_text(note+'\n')
            print(note,flush=True)
            proc.wait(timeout=106)
        except BrokenPipeError:
            proc.wait(timeout=10)
        except BaseException:
            if proc.poll() is None:proc.kill()
            raise
        out.seek(0);err.seek(0)
        return subprocess.CompletedProcess(['ssh'],proc.returncode,out.read(),err.read())

def transport(binding):
    data=json.loads(binding.read_text())
    check(data['peer']=='192.168.3.103' and data['boot_id']=='717ffe79-92d6-44ea-80ed-e52a7fd3abc7','session')
    return ['ssh','-T','-i',data['key'],'-o','IdentitiesOnly=yes','-o','BatchMode=yes','-o','StrictHostKeyChecking=yes','-o',
        'UserKnownHostsFile='+data['known_hosts'],'-o','ConnectTimeout=6','-o','ServerAliveInterval=6','-o','ServerAliveCountMax=2','root@'+data['peer']]

def run(d,dest,binding,policy_test=False,mce=False,pack=False):
    command=transport(binding)
    global names
    if pack:
        names=['current.rpm','hadk2.rpm']
    elif policy_test:
        names=['mce-private'] if mce else ['marble-light-check.so']
    ext,body=scripts()
    parts=pack_inputs(d) if pack else inputs(d,policy_test)
    if policy_test:
        refs=d.parent/'adaptation-rc1-20261218/ref/mce-1.122.7'
        for k in ['mce.h','datapipe.h','musl-compatibility.h']:parts['source/'+k]=refs/k
        parts['source/light-policy.c']=here/'light-policy.c'
        if mce:
            parts={k:v for k,v in parts.items() if k.startswith('tools/')}
            parts.update(runpy.run_path(str(here/'mce-source.py'))['inputs'](d,dest))
    elif not pack:
        import channel
        fresh=dest/'sensorfw'
        channel.materialize(d,fresh)
        for path in fresh.rglob('*'):
            if path.is_file():parts['source/'+str(path.relative_to(fresh))]=path
        qt=dest/'qt'
        runpy.run_path(str(here/'qt-source.py'))['patched'](d,qt)
        for path in qt.rglob('*'):
            if path.is_file():parts['source/qt/'+str(path.relative_to(qt))]=path
    recipe=here/('pack-policy.sh' if pack else 'mce-build.sh' if mce else 'policy-build.sh' if policy_test else 'compile.sh')
    submit(command,dest,parts,ext,body,recipe)

def submit(command,dest,parts,ext,body,recipe):
    (dest/'inside.sh').write_text(body)
    (dest/'compile.sh').write_bytes(recipe.read_bytes())
    for k in ['inside.sh','compile.sh']:parts[k]=dest/k
    for k,src in list(parts.items()):
        if k.startswith('source/') and src.parent==here:
            out=dest/src.name;out.write_bytes(src.read_bytes());parts[k]=out
    manifest=dest/'inputs.sha256';manifest.write_text(''.join(digest(f)+'  '+n+'\n' for n,f in sorted(parts.items())))
    cmd=ext.replace('MANIFEST_PIN',digest(manifest))
    (dest/'invoke.sh').write_text(cmd)
    for text in (body,cmd,(dest/'compile.sh').read_text()):subprocess.run(['sh','-n'],input=text,text=True,check=True)
    parts['inputs.sha256']=manifest
    r=send_paced(command+[shlex.join(['sh','-c',cmd])],parts,dest)
    files={}
    def consume(m):
        check(m[1] in names and m[1] not in files,'unexpected output')
        files[m[1]]=base64.b64decode(''.join(m[2].split()),validate=True)
        return 'returned='+m[1]+'\n'
    log=re.sub(r'^output_begin=([\w.-]+)\n([a-zA-Z0-9+/=\n]+?)^output_end=\1\n',consume,r.stdout.decode(errors='replace'),flags=re.M)
    check('output_begin=' not in log,'partial transfer')
    log+=r.stderr.decode(errors='replace')+'exit='+str(r.returncode)+'\n'
    (dest/'build.log').write_text(log);print(log,flush=True)
    check(r.returncode==0 and 'private_build_cleaned=yes|rc=0' in log and files.keys()==set(names),'build')
    for name,b in files.items():
        check(hashlib.sha256(b).hexdigest()+'  '+name in log.splitlines() and 0<len(b)<(900000 if name=='mce-private' else 400000),name)
        (dest/name).write_bytes(b)
if __name__=='__main__':
    os.umask(0o077)
    check(len(sys.argv)==5 and sys.argv[1] in ('--build-tmpfs','--build-policy-test','--build-mce','--package-mce') and re.fullmatch(r'build\d+',sys.argv[3]),'use MODE WORK_DIR buildN BINDING')
    lock=open(__file__,'rb')
    fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
    output=Path(sys.argv[2]).resolve();target=output/sys.argv[3];target.mkdir()
    mode=sys.argv[1]
    run(output,target,Path(sys.argv[4]),mode in ('--build-policy-test','--build-mce'),mode=='--build-mce',mode=='--package-mce')

