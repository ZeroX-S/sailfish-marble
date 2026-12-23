"""Produce one idle-screen Adreno test. No hardware configuration changes."""
from pathlib import Path
import hashlib,re,sys,subprocess
from build_client import source,nt,gpu
def render(d,build,scenario):
    nt.check(re.fullmatch('build[0-9]+',build),'binary')
    directory=d/build
    nt.check((directory/'wayland.c').read_text()==source(d),'frame source')
    digest=nt.digest(directory/'client')
    log=(directory/'build.log').read_text()
    nt.check(digest+'  client\n' in log and log.endswith('exit=0\n'),'native build')
    templates={'model':'cover-current cover-board cover-current2',
               'panel':'panel-board panel-current panel-board2'}
    sequence=templates[scenario]
    base=(gpu/'observe.sh').read_text()
    head=base[:base.index('case "$(sha256sum "$PROBE"')]
    tail=base[base.index('phase done\necho 0'):]
    control=r'''
[ "$(cat "$kg/device/power/runtime_status")" = suspended ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(pidof lipstick):$(pidof sensorfwd):$(pidof pulseaudio)" = 14607:28900:14539 ]
[ "$(rpm -q libhybris)" = libhybris-0.0.5.58-1.14.1.bso.marble1.aarch64 ]
[ "$(od -An -tx1 /proc/device-tree/soc@0/gpu@3d00000/qcom,chipid|tr -d ' \n')" = 07030002 ]
[ ! -e /proc/device-tree/soc@0/gpu@3d00000/qcom,gpu-model ]
echo 'PIN  '$PROBE|sha256sum -c -
echo 'binary=PIN'
taskset -c 0 nice -n 19 sha256sum -c - <<'PINS'
8af4adb55ac16f733b34224475426e7dbe51cf3031516a1e85d45dd60a13fb61  /usr/lib64/libhybris-common.so.1
733302559477eff145ca29dbd340ab72c492a051d71a0028d430cb901eaebb57  /usr/lib64/libEGL.so.1
b44f765bdc401e3904f1f7fde8a9c9a0ba36d7218121ac8d85b3ff340b70c94c  /usr/lib64/libGLESv2.so.2
3b6461399d49dfde9649f775357a6fa965c3b2a0a4c3a64528e5c9e4719d5fe0  /vendor/lib64/egl/libEGL_adreno.so
ee349b0a7486cc0db71046f1942db4dbbf590f6e975bc09d2a1924fb92663254  /vendor/lib64/egl/libGLESv2_adreno.so
59961dd6de8b5948f3981ebd5b09ae9a8014805f51dab4bc2acbea3246aabf97  /vendor/lib64/libadreno_utils.so
3269e832469cc7e8240adc1c00310f4df1cda99e1662cece3a2124c285a0b961  /vendor/lib64/libgsl.so
PINS
cp "$PROBE" frames
chmod 711 "$w";chmod 755 frames
mkdir -m700 runtime
chown defaultuser runtime
echo 1 > "$inst/tracing_on"
phase idle
sleep .4
for step in SEQUENCE;do
 is_idle
 phase "$step"
 sample=$(echo "$step"|cut -d- -f1)
 view=$(echo "$step"|cut -d- -f2|tr -d 2)
 rc=0
 "$bb" timeout -k 1 8 taskset -c 0 nice -n 19 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin HOME="$w/runtime" XDG_RUNTIME_DIR="$w/runtime" LC_ALL=C EGL_PLATFORM=null HYBRIS_EGLPLATFORM=null "$w/frames" "$sample" "$view" > "$step.log" 2> "$step.err" ||rc=$?
 cat "$step.log";head -c 450 "$step.err"
 echo "test=$step|rc=$rc"
 [ "$rc" = 0 ] && [ "$(grep -c '^pixel=' "$step.log")" = 2 ] ||exit 9
 [ -z "$(tr -d ' 0\n' < "$kg/gpufaults")" ]
 sleep .5
 is_idle
 counters "$step"
done
'''.replace('PIN  ',digest+'  ').replace('binary=PIN','binary='+digest).replace('SEQUENCE',sequence)
    script=head+control+tail
    nt.check('LD_LIBRARY_PATH' not in script and 'turnip' not in script.lower(),'default path')
    subprocess.run(['sh','-n'],input=script,text=True,check=True)
    return script
if __name__=='__main__':print(render(Path(sys.argv[1]).resolve(),sys.argv[2],sys.argv[3]),end='')
