#!/bin/bash
# QEMU only. Use an unused numeric suffix for new artifacts.
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../../../../../../.." && pwd -P)
d=$root/work/marble-mainline/sleep-20261219
n=${1:-$(date +%Y%m%d%H%M%S)}
[[ $n =~ ^[0-9]{8,16}$ ]]
for kind in rtc cancel rpm slow-rpm timing-rpm slow-timing-rpm;do
  [ ! -e "$d/$kind$n.log" ]
  python3 -B "$here/run.py" "$d" "$kind" "$n"
done
python3 -B - "$here" "$d" "$n" <<'PY'
from pathlib import Path
import sys,json,runpy
here,d=map(Path,sys.argv[1:3]);n=sys.argv[3]
v=runpy.run_path(str(here/'verify.py'))
def log(k):return (d/(k+n+'.log')).read_text()
v['safe'](log('rtc'))
v['exact'](log('rtc'),'pl031_cycle=pass','stage=after|success=1|failed=0|irq=')
print('cancel_ms',v['client'](log('cancel'),True))
obs={}
for k in ('rpm','slow-rpm','timing-rpm','slow-timing-rpm'):
    obs[k]=v['integrated'](log(k),k.startswith('slow-'),True,'timing-' in k)
with (d/('repeat-'+n+'.json')).open('x') as f:print(json.dumps(obs,indent=2,sort_keys=True),file=f)
print('paired=pass|cases=4|phone=0')
PY
