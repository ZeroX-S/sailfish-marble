"""Reuse the existing private numeric KGSL trace. Bind no display or input."""
from region import local,gpu,code
from pathlib import Path
import hashlib,sys,subprocess
def guard(v):
    if not v: raise ValueError('region client')
def trace(d,plan):
    jobs={'pair':'tiny tile cover panel','depth':'coverds panelds panelclear recheck','bounds':'icon narrow square wide'}
    path=d/'region1/client'
    pin=hashlib.sha256(path.read_bytes()).hexdigest()
    guard(pin=='22e00fd6c32a5ff6cc722bce809846330801894f102dcc60979851c12bb4bd4d' and code()==(path.parent/'wayland.c').read_text())
    original=(gpu/'observe.sh').read_text()
    head=original[:original.index('case "$(sha256sum "$PROBE"')]
    tail=original[original.index('phase done\necho 0'):]
    script=head+r'''[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(pidof sensorfwd)" = 28900 ]
echo "PIN  $PROBE" |sha256sum -c -
cp "$PROBE" frames
chmod 711 "$w";chmod 755 frames
mkdir -m755 path
ln -s /vendor/lib64/egl/eglSubDriverAndroid.so path/eglSubDriverAndroid.so
mkdir -m700 runtime
chown defaultuser runtime
echo 1 > "$inst/tracing_on"
phase idle
sleep .38
for step in JOBS;do
 is_idle
 phase "$step"
 rc=0
 "$bb" timeout -k 1 8 taskset -c 0 nice -n 19 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin HOME="$w/runtime" XDG_RUNTIME_DIR="$w/runtime" LC_ALL=C EGL_PLATFORM=null HYBRIS_EGLPLATFORM=null HYBRIS_LD_LIBRARY_PATH="$w/path:/usr/libexec/droid-hybris/system/lib64:/system/lib64:/odm/lib64:/vendor/lib64" "$w/frames" "$step" >"$step.log" 2>"$step.err" ||rc=$?
 cat "$step.log";head -c 450 "$step.err"
 echo "step=$step|rc=$rc"
 [ "$rc" = 0 ] && [ "$(grep -c '^pixel=' "$step.log")" = 2 ] ||exit 9
 [ -z "$(tr -d ' 0\n' < "$kg/gpufaults")" ]
 sleep .5
 is_idle
 counters "$step"
done
'''.replace('JOBS',jobs[plan]).replace('PIN',pin)+tail
    subprocess.run(['sh','-n'],input=script.encode(),check=True)
    return script
if __name__=='__main__':print(trace(Path(sys.argv[1]),sys.argv[2]))
