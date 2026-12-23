"""Measure the native path without a temporary libhybris library search path."""
from pathlib import Path
import sys,runpy,subprocess
here=Path(__file__).resolve().parent
trace=runpy.run_path(str(here/'region-run.py'))['trace']
s=trace(Path(sys.argv[1]),'pair')
s=s[:s.index('mkdir -m755 path')]+s[s.index('mkdir -m700 runtime'):]
s=s[:s.index(' HYBRIS_LD_LIBRARY_PATH=')]+s[s.index(' "$w/frames" "$step"'):]
s=s.replace('for step in tiny tile cover panel;','for step in cover panel;')
s=s.replace('echo 1 > "$inst/tracing_on"', '''rpm -V --noscripts libhybris libhybris-libEGL libhybris-libGLESv2 adaptation-marble-egl-subdriver
[ "$(rpm -q libhybris)" = libhybris-0.0.5.58-1.14.1.bso.marble1.aarch64 ]
echo '15d14f2d20787b610509ed1fa8220021bc0c02b8af008061e6024313ae5a323b  /usr/lib64/libhybris-platformcommon.so.1.0.0'|sha256sum -c -
echo 1 > "$inst/tracing_on"''')
s=s.replace('cat "$step.log";head -c 450 "$step.err"','''cat "$step.log";head -c 450 "$step.err"
 [ "$(cat "$step.err")" = "renderer=Adreno (TM) 730" ]''')
if 'LD_LIBRARY_PATH' in s or 'turnip' in s.lower():raise ValueError('not default')
subprocess.run(['sh','-n'],input=s,text=True,check=True)
print(s)
