#!/usr/bin/env python3
"""No display access, no production bus. Only a private filter and observer."""
import tarfile,sys,io,os,re,subprocess
from pathlib import Path
from prepare import here,assemble,check,sha

ORIGINAL='0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e'
CANDIDATE='a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d'
def make(d,hardware,absent=False,version=None):
    packed,_=assemble(d,d/'build8')
    with tarfile.open(fileobj=io.BytesIO(packed)) as archive:
        entries={f.name:archive.extractfile(f).read() for f in archive if f.name not in ('SHA256SUMS','current.rpm','hadk2.rpm','previous.rpm','transaction.sh','light-reader')}
    def text(key):return entries[key].decode()
    def put(key,data):entries[key]=data.encode()
    check(sha((d/'build9/marble-light-check.so').read_bytes())=='13df473e44209d3491db8d716ab0a914823679b913d74f1101ec5e7a895249e0','test module')
    entries['marble-light-check.so']=(d/'build9/marble-light-check.so').read_bytes()
    entries['libalssensor-qt5.so']=(d/'build8/libalssensor-qt5.so').read_bytes()
    entries["libqtsensors_sensorfw.so"]=(d/"build8/libqtsensors_sensorfw.so").read_bytes()
    top=text('outer.sh').replace('for mode in missing stock patched absent prior both;do','for mode in both;do').replace('timeout -k 2 14','timeout -k 2 22').replace(' lib/* light-reader',' lib/*')
    if not hardware:
        for path in list(entries):
            if path.startswith('lib/') or path=='als-worker':entries.pop(path)
        entries['policy-source.sh']=(here/'policy-source.sh').read_bytes()
        top=top.replace('chmod 711 "$base" lib','chmod 711 "$base"').replace('chmod 755 als-worker lib/*','chmod 755 policy-source.sh')
        top=top.replace(' LD_LIBRARY_PATH="$base/lib" MARBLE_ALS_TRACE=1 "$base/als-worker"',' /bin/sh "$base/policy-source.sh"')
        top=top.replace('fixture_input=0','fixture_input=1')
    if absent:
        check(not hardware,'fixture only')
        top=top.replace('for mode in both;do','for mode in absent;do')
    put('outer.sh',top)
    view=text('view.sh').replace('cp inner.sh light-reader','cp inner.sh').replace(' "$r/run/light-reader"','')
    view=view.replace('exec env -i PATH=', '''mkdir -p "$r/etc/mce" "$r/var/lib/mce" "$r/run/mce" "$r/run/mce-upper" "$r/run/mce-work"
mcedir=$r/usr/lib64/mce/modules
mount -t overlay -o "lowerdir=$mcedir,upperdir=$r/run/mce-upper,workdir=$r/run/mce-work,nodev,nosuid" overlay "$mcedir"
cp marble-light-check.so "$mcedir/"
mount -o remount,ro,nodev,nosuid "$mcedir"
cp /etc/mce/10mce.ini /etc/mce/20als-defaults.ini "$r/etc/mce/"
printf '[Modules]\\nModules=filter-brightness-als;marble-light-check;\\n' >"$r/etc/mce/99-test.ini"
exec env -i PATH=''')
    inner=text('inner.sh').split('sessions=1')[0]+(here/'policy-run.sh').read_text()+'\nkill -TERM "$fw"\nwait "$fw" || :\n'
    program=(here/'run.sh').read_text()
    program=program[:program.index('"$bb" timeout -k 3 22')]+program[program.index('"$bb" timeout -k 3 45'):]
    if version:
        check(version in ('--candidate','--control'),'version')
        expected=ORIGINAL
        if version=='--candidate':
            binary=(d/'build14/mce-private').read_bytes()
            check(sha(binary)==CANDIDATE,'MCE digest')
            expected=CANDIDATE
            entries['mce-private']=binary
            view=view.replace('exec env -i PATH=', '''cp mce-private "$r/run/mce-private"
chmod 700 "$r/run/mce-private"
exec env -i PATH=''')
            inner=inner.replace('exec /usr/libexec/marble-official/mce/mce ', 'exec /run/mce-private ')
        inner=inner.replace("awk '$6~/mce",'''image=$(sha256sum "/proc/$mce/exe"|cut -d' ' -f1)
[ "$image" = EXPECTED_EXEC ]
grep -Fq /libmarblealsadaptor-qt5.so /proc/"$fw"/maps
if grep -Eq 'libhybrissensorfw|libhybrisalsadaptor' /proc/"$fw"/maps;then exit 62;fi
echo "private_image=$image|pid=$mce|caps=0|binder=0"
awk '$6~/mce'''.replace('EXPECTED_EXEC',expected))
        program=program.replace('before=$(ids)', '''[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
for slot in /run/marble-alscc.* /run/marble-usbcc.* /run/marble-als-live.*;do
 [ ! -e "$slot" ] ||exit 57
done
before=$(ids)''').replace('45 unshare','45 taskset -c 0 nice -n 19 unshare')
        check('private_image=' in inner and 'taskset -c 0 nice -n 19' in program,'private proof')
    put('view.sh',view)
    put('inner.sh',inner)
    for script in [program,top,view,inner]:
        subprocess.run(['sh','-n'],input=script,text=True,timeout=3,check=True)
    put('SHA256SUMS',''.join(sha(b)+'  '+k+'\n' for k,b in sorted(entries.items())))
    out=io.BytesIO()
    with tarfile.open(fileobj=out,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for k,b in sorted(entries.items()):
            info=tarfile.TarInfo(k);info.mode=0o600;info.size=len(b);t.addfile(info,io.BytesIO(b))
    result=out.getvalue()
    return result,program.replace('ARCHIVE_SHA',sha(result))
if __name__=='__main__':
    os.umask(0o077)
    d,tag=Path(sys.argv[1]),sys.argv[2]
    check(re.fullmatch(r'(fixture|sensor|absent)[0-9]+',tag),'tag')
    check(len(sys.argv) in (3,4),'workdir tag [--candidate|--control]')
    data,prog=make(d,tag.startswith('sensor'),tag.startswith('absent'),*sys.argv[3:])
    for name,b in [('tar',data),('sh',prog.encode())]:
        with (d/f'{tag}.{name}').open('xb') as stream:stream.write(b)
