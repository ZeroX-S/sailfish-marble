#!/usr/bin/env python3
"""Policy RPM proof with preflight failure, private switch and file rollback."""
import io,tarfile,os,sys,re,subprocess
from pathlib import Path
from headers import check,digest
from policy import make,ORIGINAL,CANDIDATE,sha,here
from prepare import PIN

RPM={
    'current.rpm':'35decd8c1270a8def5f472454e0b0b661fd3978fd2bcf51ee1ea81391cb37c67',
    'hadk2.rpm':'8a18fa757319dd7b0fc8fbbe7234f2dd8a71e316bdc28f6f23db0f821a9f861f',
    'previous.rpm':'16eb517af3af8dff4cf7d1722a1d2af5723ab499a211f035f3006f5c22933e59'}
MCE='/usr/libexec/marble-als/mce'
DROP='/usr/lib/systemd/system/mce.service.d/99-marble-light.conf'
CONF='ed017cf696473348f484c9fb6e67fdbe26d6c3a33de575b3a5352c01328e604b'
QT='/usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so'
CHANNEL='/usr/lib64/marble-als/libalssensor-qt5.so'
SENSOR='/usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf'
PAYLOAD={MCE:CANDIDATE,DROP:CONF,QT:PIN[Path(QT).name],CHANNEL:PIN[Path(CHANNEL).name],
         SENSOR:'dca82df074c688de4608924c4ce40ec0a6411296f1feab0f0f156f8f13fe40fe'}

def replace(s,before,after):
    check(s.count(before)==1,'unexpected hook '+before)
    return s.replace(before,after)

def verify_files(d):
    result={}
    for name,pin in RPM.items():
        if name=='previous.rpm':
            p=d.parent/'adaptation-rc1-20261218/als/output/adaptation-marble-sensorfw-als-0.15.3-1.aarch64.rpm'
        else:
            p=d/'build16'/name
            check(digest(p)==pin and p.read_bytes()==(d/'build17'/name).read_bytes(),name)
            paths=subprocess.check_output(['bsdtar','-tf',p],timeout=4,text=True).splitlines()
            dirs={'./usr/lib64/marble-als'+k for k in ('','/qt5','/qt5/plugins','/qt5/plugins/sensors')}
            dirs.add('./usr/libexec/marble-als')
            check(len(paths)==10 and set(paths)==dirs|{'.'+k for k in PAYLOAD},paths)
            for k,h in PAYLOAD.items():
                check(sha(subprocess.check_output(['bsdtar','-xOf',p,'.'+k],timeout=4))==h,k)
        check(digest(p)==pin,name)
        result[name]=p.read_bytes()
    return result

def transaction():
    script=here/'transaction.sh'
    check(digest(script)=='ae90c1d8290c2e00cfff3d7bd92220eb4d4cf4363a4adfba084d3ae938104b74','old script')
    s=script.read_text()
    s=replace(s,'-0.15.3-2.aarch64','-0.15.3-3.aarch64')
    s=replace(s,'-0.15.3-2.hadk2.5','-0.15.3-3.hadk2.6')
    s=replace(s,'6aa13852bdde1ec426edbf3463bd38be7475bd2d2f58e486cd6f8ccf018d25cf',RPM['current.rpm'])
    s=replace(s,'e3d93725354bc6dc9e61ab5d7474912282182cf935333115cf899cc61f729284',RPM['hadk2.rpm'])
    s=replace(s,'cp -p "$cfg" "$r$cfg"',r'''cp -p "$cfg" "$r$cfg"
exe=/usr/libexec/marble-als/mce
override=/usr/lib/systemd/system/mce.service.d/99-marble-light.conf
scale=/etc/mce/92-marble-dt2w-scale.ini
base=/usr/libexec/marble-official/mce/mce
unit=/usr/lib/systemd/system/mce.service
orig=/etc/systemd/system/mce.service.d/99-marble-dt2w-scale.conf
for f in "$scale" "$base" "$unit" "$orig";do
 [ -f "$f" ] && [ ! -L "$f" ] ||exit 46
 mkdir -p "$r$(dirname "$f")"
 cp -p "$f" "$r$f"
done
untouched(){
 for f in "$base" "$scale" "$orig" "$unit";do cmp "$f" "$r$f";done
 for f in "$override" "$exe";do
  [ ! -e "$f" ] && [ ! -L "$f" ] && [ ! -e "$r$f" ] && [ ! -L "$r$f" ] ||exit 47
 done
}
untouched
grep -Fx 'ExecStart=/usr/sbin/mce --systemd' "$r$unit"
grep -Fx 'BindReadOnlyPaths=/usr/libexec/marble-official/mce/mce:/usr/sbin/mce' "$r$orig"''')
    s=replace(s,'db -U --test current.rpm',r'''grep -F 'adaptation-marble-halium-official-std = 0.1-19.hadk2.2' "$t/reject"
[ "$(findmnt -nr -o FSTYPE --target "$r$scale")" = tmpfs ]
[ "$(stat -c %i "$r$scale")" != "$(stat -c %i "$scale")" ] || [ "$(stat -c %d "$r$scale")" != "$(stat -c %d "$scale")" ]
printf '\n# test only\n' >> "$r$scale"
if db -U current.rpm >"$t/refused" 2>&1;then exit 48;fi
grep -F '92-marble-dt2w-scale.ini: FAILED' "$t/refused" ||{ cat "$t/refused";exit 49; }
cp -p "$scale" "$r$scale"
db -qa --qf "$qf"|sort|cmp - "$t/original"
live|cmp - "$t/original-files"
untouched
echo 'preflight=refused|case=wrong-touch-scale|headers=795|files_unchanged=1'
db -U --test current.rpm''')
    s=replace(s,'cmp "$r$cfg" "$cfg"',r'''cmp "$r$cfg" "$cfg"
[ "$(stat -c %u:%g:%a "$r$exe")" = 0:0:755 ]
[ "$(stat -c %u:%g:%a "$r$override")" = 0:0:644 ]
[ ! -L "$r$exe" ] && [ ! -L "$r$override" ] ||exit 52
cp "$r$exe" ./mce-private
cp "$r$override" ./start.conf
grep -Fx 'ExecStart=' start.conf
grep -Fx 'ExecStart=/usr/libexec/marble-als/mce --systemd' start.conf
echo "entrypoint=package|reload=0|production=untouched"''')
    return replace(s,'rpm -qa --qf "$qf"|sort|cmp - "$t/original"',r'''untouched
echo "downgrade=clean|old_bind=retained|new_dropin=absent|new_exe=absent"
rpm -qa --qf "$qf"|sort|cmp - "$t/original"''')

def compose(d,hardware=False,absent=False):
    raw,prog=make(d,hardware,absent,'--candidate')
    prog=replace(prog,sha(raw),'ARCHIVE_SHA')
    with tarfile.open(fileobj=io.BytesIO(raw)) as archive:
        parts={f.name:archive.extractfile(f).read() for f in archive if f.name!='SHA256SUMS'}
    # The executable plus channel and client MUST come from the installed RPM.
    for name in ('mce-private',Path(CHANNEL).name,Path(QT).name):del parts[name]
    parts.update(verify_files(d))
    parts['transaction.sh']=transaction().encode()
    stage=r'''mkdir "$r/run/bin-upper" "$r/run/bin-work"
mount -t overlay -o "lowerdir=$r/usr/libexec,upperdir=$r/run/bin-upper,workdir=$r/run/bin-work,nodev,nosuid" overlay "$r/usr/libexec"
[ "$(findmnt -nr -o FSTYPE --mountpoint "$r/usr/libexec")" = overlay ]
mkdir "$r/usr/libexec/marble-als"
cp mce-private "$r/usr/libexec/marble-als/mce"
chmod 755 "$r/usr/libexec/marble-als/mce"
mount -o remount,ro,nodev,nosuid "$r/usr/libexec"
cp /etc/mce/93-marble-memory.ini "$r/run/expected-modules"'''
    parts['view.sh']=replace(parts['view.sh'].decode(),'cp mce-private "$r/run/mce-private"\nchmod 700 "$r/run/mce-private"',stage).encode()
    inner=replace(parts['inner.sh'].decode(),'exec /run/mce-private ', 'exec /usr/libexec/marble-als/mce --systemd ')
    inner=replace(inner,'cat >private.conf', (here/'policy-loader.sh').read_text()+'\ncat >private.conf')
    parts['inner.sh']=inner.encode()
    top=replace(parts['outer.sh'].decode(),'timeout -k 2 22','timeout -k 2 37')
    parts['outer.sh']=top.encode()
    trigger='"$bb" timeout -k 3 45 taskset'
    trial='''"$bb" timeout -k 3 32 taskset -c 0 nice -n 19 unshare --mount --propagation private --net --ipc --pid --fork --kill-child sh ./transaction.sh
[ ! -e test-rpm/root ] ||exit 85
sha256sum -c - <<'INSTALLED'
'''+''.join(PAYLOAD[k]+'  '+n+'\n' for k,n in [(CHANNEL,Path(CHANNEL).name),(QT,Path(QT).name),(MCE,'mce-private'),(DROP,'start.conf')])+'INSTALLED\n'
    prog=replace(prog,trigger,trial+trigger)
    for body in [prog]+[data.decode() for k,data in parts.items() if k.endswith('.sh')]:
        subprocess.run(['sh','-n'],input=body,text=True,timeout=3,check=True)
    parts['SHA256SUMS']=''.join(sha(data)+'  '+k+'\n' for k,data in sorted(parts.items())).encode()
    out=io.BytesIO()
    with tarfile.open(fileobj=out,mode='w',format=tarfile.USTAR_FORMAT) as tar:
        for name,data in sorted(parts.items()):
            info=tarfile.TarInfo(name);info.size=len(data);info.mode=0o600
            tar.addfile(info,io.BytesIO(data))
    b=out.getvalue()
    return b,replace(prog,'ARCHIVE_SHA',sha(b))

if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve();tag=sys.argv[2]
    check(re.fullmatch(r'pkg-(absent|fixture|sensor)[0-9]+',tag),'case name')
    data,script=compose(d,tag.startswith('pkg-sensor'),tag.startswith('pkg-absent'))
    for key,blob in [('tar',data),('sh',script.encode())]:
        with (d/(tag+'.'+key)).open('xb') as f:f.write(blob)
    print(tag,len(data),sha(data))
