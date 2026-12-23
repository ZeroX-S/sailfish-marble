#!/usr/bin/env python3
"""Prove that the retired raw slot planner cannot emit a patch, even with -O."""
import argparse
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('capture',type=Path)
a=p.parse_args()
source=Path(__file__).with_name('plan-gpt-a-recovery.py')
spec=importlib.util.spec_from_file_location('recovery_plan',source)
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
g=json.loads((a.capture/'geometry.json').read_text())
primary=(a.capture/'primary.bin').read_bytes()
backup=(a.capture/'backup.bin').read_bytes()
groups=0
for inputs in [(primary,backup,g),(b'',b'',{}),(None,None,None)]:
    try:m.plan(*inputs)
    except RuntimeError as error:
        assert 'raw A/B activation is disabled' in str(error)
        groups+=1
    else:raise AssertionError('retired raw planner emitted a plan')

with tempfile.TemporaryDirectory(prefix='marble-disabled-slot-plan-') as temp:
    for optimization in [[],['-O']]:
        output=Path(temp)/('optimized' if optimization else 'normal')
        run=subprocess.run([sys.executable,*optimization,str(source),str(a.capture),str(output)],capture_output=True,text=True,timeout=10)
        assert run.returncode!=0 and 'raw A/B activation is disabled' in run.stderr
        assert not output.exists(),'disabled planner created an artifact directory'
        groups+=1
print(f'gpt_activation_guard_test=ready|groups={groups}|raw_slot_plans=disabled|patch_files=0|phone_writes=0')
