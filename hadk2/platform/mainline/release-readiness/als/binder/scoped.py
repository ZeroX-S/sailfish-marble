#!/usr/bin/env python3
"""Check whether the staged Qt path works without hiding the distribution plugin."""
import io,os,re,subprocess,sys,tarfile
from pathlib import Path
from passthrough import bundle,replace,sha,need
from policy_trial import RPM,CHANNEL,QT
def scoped(d,original=False,from_rpm=True):
    raw,script=bundle(d,'candidate')
    with tarfile.open(fileobj=io.BytesIO(raw)) as arc:
        parts={f.name:arc.extractfile(f).read() for f in arc if f.name!='SHA256SUMS'}
    view=parts['view.sh'].decode()
    # One serial test process. Its private tmpfs tree mirrors the RPM path.
    standard='/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so'
    prefix='/usr/lib64/marble-als/qt5/plugins'
    qt=prefix+'/sensors/libqtsensors_sensorfw.so'
    begin=view.index('  client=$r/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so')
    end=view.index(';;',begin)
    view=view[:begin]+'''  mkdir -p "$r/run/plugin/sensors"
  cp libqtsensors_sensorfw.so "$r/run/plugin/sensors/"
  chmod 755 "$r/run/plugin" "$r/run/plugin/sensors"
  chmod 644 "$r/run/plugin/sensors/libqtsensors_sensorfw.so"
  mount -t overlay -o "lowerdir=$r/usr/lib64/marble-als,upperdir=$r/run/als-upper,workdir=$r/run/als-work,nodev,nosuid" overlay "$r/usr/lib64/marble-als"
  mkdir -p "$r/usr/lib64/marble-als/qt5/plugins"
  chmod 755 "$r/usr/lib64/marble-als/qt5" "$r/usr/lib64/marble-als/qt5/plugins"
  mount --bind "$r/run/plugin" "$r/usr/lib64/marble-als/qt5/plugins"
  mount -o remount,bind,ro,nodev,nosuid "$r/usr/lib64/marble-als/qt5/plugins"'''+view[end:]
    view=replace(view,'mkdir -p "$r/run/plugin/sensors"','mkdir -p "$r/run/plugin/sensors" "$r/run/als-upper" "$r/run/als-work"')
    inner=parts['inner.sh'].decode()
    inner=replace(inner,'qt_plugin='+standard,'qt_plugin='+qt)
    inner=replace(inner,'QT_PLUGIN_PATH=/usr/lib64/qt5/plugins','QT_PLUGIN_PATH='+prefix)
    inner=replace(inner,' inode=$(stat -Lc %i "$qt_plugin")',''' echo 'a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820  /usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so'|sha256sum -c -
 awk '$2~/x/ && $6~/libqtsensors_sensorfw.so$/ {print "sensor_module="$6}' /proc/"$client"/maps | sort -u
 inode=$(stat -Lc %i "$qt_plugin")''')
    if not original:
        view=replace(view,'  mount -t overlay -o "lowerdir=$r/usr/lib64/marble-als', '''  chmod 755 "$r/run/als-upper"
  mount -t overlay -o "lowerdir=$r/usr/lib64/marble-als''')
        inner=replace(inner,'qt_plugin='+qt,'''qt_plugin='''+qt+'''
stat -c 'scoped_mode=%a|%n' /usr/lib64/marble-als /usr/lib64/marble-als/qt5 /usr/lib64/marble-als/qt5/plugins "$qt_plugin"
capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'test -r '''+qt+''' && echo plugin_visible=100000' ''')
        inner=replace(inner,'QT_PLUGIN_PATH=', 'QT_DEBUG_PLUGINS=1 QT_PLUGIN_PATH=')
        inner=replace(inner,' cat /run/qt.log',' grep -E "^qt_|libqtsensors_sensorfw.so|^sensorfw:|already registered|warning:" /run/qt.log | tail -14')
    if from_rpm:
        need(not original,'RPM path')
        packed=(d.parent/'sensor-events-20261219/build16/current.rpm').read_bytes()
        need(sha(packed)==RPM['current.rpm'],'package')
        parts['policy.rpm']=packed
        for component in (CHANNEL,QT):del parts[Path(component).name]
        begin=view.index('  mkdir -p "$r/run/plugin/sensors"')
        end=view.index(';;',begin)
        view=view[:begin]+"""  mount --bind "$r/run/extract/usr/lib64/marble-als" "$r/usr/lib64/marble-als"
  mount -o remount,bind,ro,nodev,nosuid "$r/usr/lib64/marble-als"
  cmp "$r/usr/lib64/marble-als/libalssensor-qt5.so" "$r$plugin/libalssensor-qt5.so"
  echo "bundle_source=rpm|private_channel=1|system_qt_preserved=1" """+view[end:]
        view=replace(view,'plugin=/usr/lib64/sensord-qt5', """mkdir -p "$r/run/extract"
rpm2cpio policy.rpm > "$r/run/payload"
(cd "$r/run/extract";umask 022; /usr/libexec/marble-official/busybox cpio -idu < ../payload)
[ "$(stat -c %a "$r/run/extract/usr/lib64/marble-als")" = 755 ]
plugin=/usr/lib64/sensord-qt5""")
        view=replace(view,'cp libalssensor-qt5.so "$r$plugin/libalssensor-qt5.so"', 'cp "$r/run/extract/usr/lib64/marble-als/libalssensor-qt5.so" "$r$plugin/libalssensor-qt5.so"')
        outer=parts['outer.sh'].decode()
        parts['outer.sh']=replace(outer,'chmod 644 libqtsensors_sensorfw.so','rpm -K --nosignature policy.rpm').encode()
        inner=replace(inner,'QT_DEBUG_PLUGINS=1 QT_PLUGIN_PATH=', 'QT_PLUGIN_PATH=')
        inner=replace(inner,' grep -E "^qt_|libqtsensors_sensorfw.so|^sensorfw:|already registered|warning:" /run/qt.log | tail -14',' cat /run/qt.log')
    for name,program in [('inner.sh',inner),('view.sh',view)]:
        subprocess.run(['sh','-n'],input=program,text=True,timeout=3,check=True)
        parts[name]=program.encode()
    parts['SHA256SUMS']=''.join(sha(b)+'  '+k+'\n' for k,b in sorted(parts.items())).encode()
    out=io.BytesIO()
    with tarfile.open(fileobj=out,mode='w',format=tarfile.USTAR_FORMAT) as tf:
        for k,b in sorted(parts.items()):
            attr=tarfile.TarInfo(k);attr.mode=0o600;attr.size=len(b);tf.addfile(attr,io.BytesIO(b))
    data=out.getvalue()
    return data,replace(script,sha(raw),sha(data))
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve();tag=sys.argv[2]
    need(re.fullmatch('scope[0-9]+',tag),tag)
    data,script=scoped(d)
    for ext,b in [('tar',data),('sh',script.encode())]:
        with (d/(tag+'.'+ext)).open('xb') as f:f.write(b)
    print(tag,len(data),sha(data))
