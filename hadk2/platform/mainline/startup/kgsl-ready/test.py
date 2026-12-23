#!/usr/bin/env python3
"""Exercise the real wait helper, and compare the remaining hardware paths exactly."""
import os
from pathlib import Path
import subprocess as sp
import sys
import tempfile

original, helpers = map(Path,sys.argv[1:])
here=Path(__file__).resolve().parent
start='prepare-sidecar-hwc2-lxc.sh'
probe='probe-phone-kgsl.sh'
helper='wait-gpu-ready.sh'
prefix='/usr/libexec/marble-kgsl-ready/'
assert (helpers/start).read_text().replace(prefix+probe,
    '/usr/libexec/marble-official/marble-halium-hwc2/'+probe)==(original/start).read_text()
after=(helpers/probe).read_text()
before=(original/probe).read_text()
device_check='"$busybox" timeout -k 2 20 "$bundle/probe-device" || fail device-ioctl'
snippet=after[after.index('if ! "$busybox" timeout -k 1 2 '):]
assert snippet.endswith(device_check+'\n') and after.replace(snippet,device_check+'\n')==before
assert (helpers/helper).read_bytes()==(here/helper).read_bytes()
assert after.count('timeout -k 1 2 '+prefix+helper)==1
unit=(here/'zz-marble-kgsl-ready.conf').read_text()
assert [x for x in unit.splitlines() if x and not x.startswith('#')]==[
    '[Service]','ExecStart=','ExecStart='+prefix+start+' start']
with tempfile.TemporaryDirectory() as td:
    d=Path(td)
    def stub(name,body):
        p=d/name
        p.write_text('#!/bin/sh\nset -eu\n'+body+'\n')
        p.chmod(0o755)
    stub('sleep','test "$1" = 0.05;echo sleep >> "$TRACE"')
    stub('dmesg',r'''
echo poll >> "$TRACE"
case "$CASE" in
    absent) exit 1 ;;
    empty) exit 0 ;;
    previous|reload) echo '[ 1.600] boot_kpi: M - DRIVER GPU Ready' ;;
esac
echo '[ 4.084426] boot_kpi: M - DRIVER KGSL Init'
echo '[ 4.087677] boot_kpi: M - DRIVER KGSL Ready'
case "$CASE" in
    previous|never) exit 0 ;;
    late|reload) n=$(grep -c poll "$TRACE");[ "$n" -ge 3 ] || exit 0 ;;
    last) n=$(grep -c poll "$TRACE");[ "$n" -ge 25 ] || exit 0 ;;
esac
echo '[ 4.350287] boot_kpi: M - DRIVER GPU Ready'
''')
    stub('bb',r'''
case "$*" in
 "timeout -k 1 2 "*)
   [ "$CASE" != timeout ] || exit 124
   exec "$5" ;;
 "timeout -k 2 20 "*/probe-device) echo probe >> "$TRACE";exit "$PROBE_STATUS" ;;
 *) exit 77 ;;
esac
''')
    for case,expected in [('ready',1),('late',3),('reload',3),('previous',25),('never',25),('last',25),('absent',25),('empty',25),('timeout',0)]:
        for result in (0,1):
            trace=d/'trace'
            trace.write_text('')
            code='fail() { echo "$1" >&2;exit 1; }\n'+snippet.replace(prefix+helper,str((helpers/helper).resolve()))
            env=dict(os.environ,PATH=str(d)+':'+os.environ['PATH'],CASE=case,TRACE=str(trace),
                     busybox=str(d/'bb'),bundle=str(d),PROBE_STATUS=str(result))
            p=sp.run(['/bin/sh','-ec',code],env=env,text=True,capture_output=True,timeout=5)
            log=trace.read_text().splitlines()
            assert log.count('poll')==expected and log[-1]=='probe' and log.count('probe')==1,(case,log)
            assert log.count('sleep')==max(0,expected-1)
            assert p.returncode==result and ('device-ioctl' in p.stderr)==bool(result)
            assert ('marble_kgsl_wait=ready|' in p.stdout)==(case in ['ready','late','last','reload'])
    print('kgsl_wait_tests=pass|cases=18|stale_marker=checked|timeout=checked|original_device_check=always|actual_gpu_access=0')
