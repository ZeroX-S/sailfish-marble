#!/usr/bin/env python3
"""Syntax and source checks, without executing device operations."""
from pathlib import Path
import subprocess
here=Path(__file__).resolve().parent
r=here.parent
paths=[here,r/'system/csd',r/'video/gallery',r/'kernel/watchdog',r/'quota',r/'kernel/sleep',r/'kernel/filesystems',r/'mtp',r/'heartbeat',r/'kernel/rescue',r/'graphics',r/'board-packages',r/'hybris/full',r/'kernel/power-abi',r/'kernel/transport']
scripts={r/'kernel/sleep/init',r/'system/next-start.sh',here/'monitor/query'}|{r/'kernel/rescue'/name for name in ('init','init-p2','recovery','usb-ecm-witness','usb-witness')}
paths.extend(r.parent/key for key in ('pinyin-compat/keyboards','adreno','light/current','idle/current','bluetooth/discovery','wifi-control/tunnel','http1-compat/session'))
scripts.update((r.parent/'wifi-control/tunnel').rglob('*.inc'))
scripts.add(r.parent/'http1-compat/session/http.inc')
scripts.add(r.parent/'kgsl-7.2.8/prepare-dtb.sh')
py={r/'kernel/rebuild/qemu-smoke.py',r/'kernel/rebuild/early-modules.py'}
py.update([r.parent/'build-fit-ram-boot.py',r.parent/'parity/render-plan.py'])
for p in paths:
    scripts.update(p.rglob('*.sh'));py.update(p.rglob('*.py'))
for f in sorted(py):compile(f.read_bytes(),f,'exec')
for f in sorted(scripts):
    shell='bash' if f.read_text().startswith(('#!/bin/bash','#!/usr/bin/env bash')) else 'sh'
    subprocess.run([shell,'-n',f],check=True)
    subprocess.run(['shellcheck','-s',shell,'-S','error',f],check=True)
print(f'syntax=pass|python={len(py)}|shell={len(scripts)}|shellcheck_min_severity=error')
