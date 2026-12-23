"""Only an independent short-lived ambient subscription and its normal close."""
from live import *
import runpy
def bundle(d):
    base=runpy.run_path(str(here/'raw-build.py'))['parts'](d)
    files={k:p.read_bytes() for k,p in base.items()}
    files['light-fields']=(d/'raw1/light-fields').read_bytes()
    need(sha(files['light-fields'])=='3b1d6960bac64080806d45025987221e777ad7af3633ae3454d9215e28682231','client')
    s=(here.parent/'release-readiness/als/read-ssc.sh').read_text().split('tar -xf')[0]
    s+=r'''echo "18fcba0f8a499bd102c4bdb3c02da23a82e293e6fa8d4002dd92a563e738e729  $PROBE"|sha256sum -c -
[ "$(cat "$panel")" = 4 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
chmod 711 "$w" lib
chmod 755 light-fields lib/*
echo "panel_before=$(cat "$panel")|sensorfwd=$(pidof sensorfwd)"
"$bb" timeout -k 2 11 taskset -c 0 nice -n 19 runuser -u defaultuser -- env -i LD_LIBRARY_PATH="$w/lib" PATH=/usr/bin:/bin LC_ALL=C "$w/light-fields" </dev/null
[ "$(state)" = "$old" ]
echo "panel_after=$(cat "$panel")|sensorfwd=$(pidof sensorfwd)|hal_unchanged=1"
'''
    return pack(files,s)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    write(d,sys.argv[2],bundle(d))
