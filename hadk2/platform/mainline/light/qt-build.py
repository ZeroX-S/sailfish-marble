"""Build the Qt backend for the normal Qt plugin directory. No optional HAL changes."""
from display import *
def go(d,slot,binding):
    need(d.name=='brightness-20261219' and re.fullmatch('qt[0-9]+',slot) and os.getuid()!=0,'scope')
    ref=d.parent/'sensor-events-20261219/build8'
    need(digest(ref/'compile.sh')=='8ea8645385d33a796ce4df6f73ddf1b6a1a5dc9741503c769a854ef7e7b77c70','recipe')
    need(digest(ref/'inputs.sha256')=='26254bd6ba3fb2fec69d32558f1104b25d21574be8377f94141662fa53e05f22','input pin')
    need(digest(src/'build.py')=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','runner')
    with (src/'build.py').open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/slot;out.mkdir()
        build.names=['libqtsensors_sensorfw.so']
        ext,inner=build.scripts()
        inner=inner.replace(' rm "$r/in.cpio"',' rm "$r/in.cpio"\n sleep 0.25')
        parts={}
        for row in (ref/'inputs.sha256').read_text().splitlines():
            h,k=row.split('  ')
            if k.startswith('tools/'):
                if not re.match('tools/(?:binutils|gcc|gcc-c[+][+]|cpp|gmp|glibc-devel|glibc-headers|linux-glibc-devel|mpc|mpfr|libstdc[+][+]-devel|qt5-qt[a-z]+-devel)-[0-9]',k):continue
                path=ref.parent/'headers'/k[6:]
                if not path.is_file():path=d.parent/'usb-supply-20261219'/k
            elif k.startswith('source/qt/'):path=ref/k[7:]
            elif k.startswith(('source/qt-api/','source/core/','source/include/','source/datatypes/')) and k.endswith('.h'):
                path=d.parent.parent/'marble/native-peripherals/sensorfw'/k[7:]
            else:continue
            need(path.is_file() and not path.is_symlink() and digest(path)==h,k)
            parts[k]=path
        for k in ['source/qt/sensorfwals.cpp','source/qt/sensorfwals.h']:
            need('m_firstEvent' in parts[k].read_text(),k)
        s=(ref/'compile.sh').read_text()
        text=s[:s.index(' gcc $flags')]+s[s.index(' # Compile all twelve'):s.index(' g++ $flags -std=gnu++11 -fno-exceptions -fPIC -shared -DQT_NO_DEBUG -DQT_PLUGIN $inc -Iqt')]
        text+="""
 cat > export.map <<'MAP'
{ global: qt_plugin_instance; qt_plugin_query_metadata; local: *; };
MAP
 for group in 1 2 3 4;do
  sleep 1
  g++ $flags -std=gnu++11 -fno-exceptions -fPIC -DQT_NO_DEBUG -DQT_PLUGIN $inc -Iqt -Iqt/.moc --param ggc-min-expand=20 --param ggc-min-heapsize=12000 -c "qt$group.cpp" -o "qt$group.o"
 done
 sleep 1
 g++ $flags -shared -Wl,--version-script=export.map qt1.o qt2.o qt3.o qt4.o \\
   -l:libsensorclient-qt5.so.1 -l:libsensordatatypes-qt5.so.1 -l:libQt5Sensors.so.5 -l:libQt5DBus.so.5 -l:libQt5Core.so.5 -o libqtsensors_sensorfw.so
"""
        text+=s[s.index('} > /run/report 2>&1'):s.index("sha256sum -c - <<'PINS'")]
        text=rep(text,'for bin in als-worker light-reader libmarblealsadaptor-qt5.so libqtsensors_sensorfw.so libalssensor-qt5.so;','for bin in libqtsensors_sensorfw.so;')
        text+="""
readelf --dyn-syms -W libqtsensors_sensorfw.so |awk '$7!="UND"&&$5=="GLOBAL"&&$6=="DEFAULT"{print $8}'|sort > exports.txt
cat exports.txt
printf 'qt_plugin_instance\\nqt_plugin_query_metadata\\n'|cmp - exports.txt
echo "exports=2|groups=4|jobs=1"
"""
        recipe=out/'qt-build.sh';recipe.write_text(text)
        need(text.count('g++ $flags')==2 and 'rpmbuild' not in text and len(parts)>80,'recipe scope')
        build.submit(build.transport(binding),out,parts,ext,inner,recipe)
if __name__=='__main__':
    os.umask(0o077)
    go(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
