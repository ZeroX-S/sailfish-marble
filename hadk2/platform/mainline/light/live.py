"""Pass the public event into the board's installed MCE on a private bus."""
from pathlib import Path
import subprocess,io,sys,tarfile,os,hashlib,re
here=Path(__file__).resolve().parent
def need(x,n):
    if not x:raise ValueError(n)
def sha(b):return hashlib.sha256(b).hexdigest()
def rep(s,a,b):
    need(s.count(a)==1,a)
    return s.replace(a,b)
def source(d):
    path=d.parent/'als-binder-20261219'
    need(sha((path/'combined2.tar').read_bytes())=='18fcba0f8a499bd102c4bdb3c02da23a82e293e6fa8d4002dd92a563e738e729','archive')
    need(sha((path/'combined2.sh').read_bytes())=='68a2f4499daa83fe3faf4793dd6c118ddf5c91cf6b913e036348d367357de6f5','session')
    with tarfile.open(path/'combined2.tar') as tar:
        parts={i.name:tar.extractfile(i).read() for i in tar if i.name not in ['policy.rpm','SHA256SUMS']}
    top=(path/'combined2.sh').read_text().split('# Append after session initialization.')[0]
    top=rep(top,'[ "$p" = 7872 ]','''[ "$p" = 28900 ]
[ "$(pidof mce)" = 335 ] && [ "$(pidof lipstick)" = 14607 ]
rpm -V --noscripts adaptation-marble-sensorfw-als adaptation-marble-sensor-inventory adaptation-marble-mce-memory
echo '5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96  /usr/lib64/marble-als/libalssensor-qt5.so
b9c2ec3a7350d16e16a192ec6c0ffdf32bd6fb86de4f4132314e7d468100a560  /usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so
a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d  /usr/libexec/marble-als/mce
0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  /proc/335/exe
93ff94534aff3796ff49f7e8ae17c6c9836451e40df6bc9cada46880bee3678c  /usr/lib64/mce/modules/marble-mempsi.so'|sha256sum -c -
ch=/usr/lib64/marble-als/libalssensor-qt5.so
ch_id=$(stat -Lc %d:%i "$ch")
ch_root=/proc/$p/root/usr/lib64/sensord-qt5/libalssensor-qt5.so
[ "$(sha256sum "$ch_root"|cut -c1-64)" = 5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96 ]
ch_id=$(stat -Lc %d:%i "$ch_root")
awk -v i="${ch_id#*:}" '$5==i&&$2~/x/&&$6~/libalssensor-qt5.so$/{n++}END{exit n!=1}' "/proc/$p/maps"
echo "channel_inode=$ch_id"
setting=$(busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_config o /system/osso/dsm/display/display_brightness)
[ "$setting" = 'v i 95' ]
echo "phone_brightness=$setting"''')
    top=rep(top,'echo "pass_mode=candidate"','echo "pass_mode=live-client"')
    top=rep(top,'timeout -k 2 17','timeout -k 2 23')
    top+=(here/'pass-live.sh').read_text()
    outer=rep(parts['outer.sh'].decode(),'rpm -K --nosignature policy.rpm','umask 077')
    outer=rep(outer,'timeout -k 2 14','timeout -k 2 18')
    view=parts['view.sh'].decode()
    view=view[:view.index('mkdir -p "$r/run/extract"')]+view[view.index('plugin=/usr/lib64/sensord-qt5'):]
    view=view[:view.index('case "$1" in')]+'''cp "$r/usr/lib64/marble-als/libalssensor-qt5.so" "$r$plugin/libalssensor-qt5.so"
mount -o remount,ro,nodev,nosuid "$r$plugin"
echo "bundle_source=installed|channel=matched|system_qt_preserved=1"
'''+view[view.index('if [ "$1" != missing ]'):]
    view=view[:view.index('mkdir "$r/run/bin-upper"')]+view[view.index('exec env -i PATH='):]
    return parts,top,outer,view
def pack(parts,top):
    for name,b in parts.items():
        if name.endswith('.sh'):subprocess.run(['sh','-n'],input=b,timeout=3,check=True)
    parts['SHA256SUMS']=''.join(sha(b)+'  '+k+'\n' for k,b in sorted(parts.items())).encode()
    stream=io.BytesIO()
    with tarfile.open(fileobj=stream,mode='w',format=tarfile.USTAR_FORMAT) as tar:
        for k,b in sorted(parts.items()):
            entry=tarfile.TarInfo(k);entry.mode=0o600;entry.size=len(b)
            tar.addfile(entry,io.BytesIO(b))
    data=stream.getvalue()
    top=rep(top,'18fcba0f8a499bd102c4bdb3c02da23a82e293e6fa8d4002dd92a563e738e729',sha(data))
    subprocess.run(['sh','-n'],input=top,text=True,timeout=3,check=True)
    return data,top
def render(d,mode):
    need(mode in ('old','new'),'profile')
    parts,top,outer,view=source(d)
    inner=parts['inner.sh'].decode()
    inner=rep(inner,'a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820','d9c3e8dcb7d1f349f2c22d2f20492fbf0004a068f32085afb563b4fcadbf30ee')
    observer=(d/'observer1/marble-light-check.so').read_bytes()
    need(sha(observer)=='a28663117c292d0023a745f808326ba1396a5e5baf6c1b7c6f9c5f6a6c21ffc1','observer')
    parts['marble-light-check.so']=observer
    view=rep(view,'filter-brightness-als;marble-light-check;','filter-brightness-als;memnotify;mempressure;marble-mempsi;marble-light-check;')
    inner=rep(inner,'[ "$(wc -l < /run/loaded)" = 2 ]','''[ "$(wc -l < /run/loaded)" = 5 ]
echo "memory=$(gdbus call --system --timeout 1 -d com.nokia.mce -o /com/nokia/mce/request -m com.nokia.mce.request.get_memory_level)"''')
    if mode=='old':
        inner=rep(inner,'exec /usr/libexec/marble-als/mce --systemd','exec /usr/libexec/marble-official/mce/mce --systemd')
        inner=rep(inner,'a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d','0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e')
    parts.update({'inner.sh':inner.encode(),'view.sh':view.encode(),'outer.sh':outer.encode()})
    return pack(parts,top)
def write(d,tag,items):
    need(d.name=='brightness-20261219' and re.fullmatch('[a-z]+[0-9]+',tag),'output')
    for suffix,payload in [('tar',items[0]),('sh',items[1].encode())]:
        with (d/(tag+'.'+suffix)).open('xb') as fp:fp.write(payload)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    write(d,sys.argv[2],render(d,sys.argv[3]))
