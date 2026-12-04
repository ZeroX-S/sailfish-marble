#!/usr/bin/env python3
"""Gate staged Wave 3B modules against the actual P1/P2 tree in Lima."""
from pathlib import Path
from collections import Counter
import hashlib
import re
import runpy
import subprocess

work = Path('/var/lib/marble-hadk/build-modem-gnss')
base = work.parent / 'build-peripherals-p1p2'
kernel = work.parent / 'marble-core-pidns'
rel = '5.10.245-gki-g992742f9cdcc'
tree = Path('lib/modules') / rel
mods = work / 'kmods'
combined = work / 'combined'
def out(*args):
    return subprocess.check_output(args, text=True).strip()
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
def require(ok, error):
    if not ok:
        raise ValueError(error)

old = sorted((base / 'verified-combined' / tree).rglob('*.ko'))
new = sorted(mods.rglob('*.ko'))
stock = (work.parent / 'android-source/device/xiaomi/sm8450-common/modules.list.vendor_dlkm').read_text().splitlines()
expected = {s for s in stock if s.startswith(('ipa', 'gsim', 'rmnet', 'rndisipa'))}
expected.update(['ipa_fmwk.ko', 'msm_memshare.ko', 'msm_sharedmem.ko', 'heap_mem_ext_v01.ko', 'glink_pkt.ko'])
require({p.name for p in new} == expected and len(old) == 207, 'inventory drift')
cmds = [p.read_text().splitlines()[0] for p in mods.rglob('.*.o.cmd')]
cc = [c for c in cmds if re.search(r'\bclang\b.* -c -o ', c) and '.mod.o ' not in c]
require(cc and all(' -flto ' in c and ' -fsanitize=cfi ' in c and '-flto=thin' not in c for c in cc), 'LTO/CFI')
require('CONFIG_LTO_CLANG_THIN= ' in (work / 'build.log').read_text(), 'build invocation')
print(f'full-LTO + CFI compiler commands: {len(cc)}')
# Reuse the baseline verifier for executable CFI tables. The QMI schema module
# exclusively exports data. Verify its empty table and complete code-symbol set.
cfi = runpy.run_path(str(base / 'verify-p1p2.py'))['cfi']
counts = Counter()
for p in new:
    if p.name == 'heap_mem_ext_v01.ko':
        symbols = [line.split() for line in out('nm', '-n', p).splitlines()]
        code = {n: int(addr, 16) for addr, kind, n in (r for r in symbols if len(r) == 3) if kind in 'tTwW'}
        require(set(code) == {'__cfi_check', '__cfi_check_fail', '__cfi_jt_start', '__cfi_jt_end'}
                and code['__cfi_jt_start'] == code['__cfi_jt_end'] and not any('.cfi_jt' in r[-1] for r in symbols), p)
        print('heap_mem_ext_v01: data exports only, empty jump table verified')
    else:
        for key, value in zip(('entries', 'relocations', 'type-check bases'), cfi(p)):
            counts[key] += value
effective = work / 'effective.symvers'
effective.write_text((base / 'effective.symvers').read_text() + (mods / 'Module.symvers').read_text())
crcs = {}
for line in effective.read_text().splitlines():
    crc, sym, *_ = line.split()
    require(sym not in crcs or crcs[sym] == int(crc, 16), ('conflicting export', sym))
    crcs[sym] = int(crc, 16)
staged = list((combined / tree).rglob('*.ko'))
require(Counter(sha(p) for p in staged) == Counter(sha(p) for p in old + new), 'combined hashes')
names = set()
for p in staged:
    name = out('modinfo', '-F', 'name', p).replace('-', '_')
    require(name not in names, name)
    names.add(name)
    require(out('modinfo', '-F', 'vermagic', p) == rel + ' SMP preempt mod_unload modversions aarch64', p)
    imports = out('modprobe', '--show-modversions', p).splitlines()
    require(imports, p)
    for line in imports:
        crc, sym = line.split()
        require(crcs.get(sym) == int(crc, 16), (p, sym, crc))
    counts['versioned imports'] += len(imports)
for opt, table in [('-F', kernel / 'System.map'), ('-E', effective)]:
    run = subprocess.run(['depmod', '-b', combined, '-a', '-e', opt, table, rel], text=True, capture_output=True)
    require(run.returncode == 0 and not (run.stderr + run.stdout).strip(), (run.stderr, run.stdout))
for p in new:
    require(p.name in out('modprobe', '-d', combined, '-S', rel, '--show-depends', p.stem), p)
print(f'{len(old)} baseline + {len(new)} new = {len(staged)}; exact vermagic; zero CRC or depmod -F/-E failures')
print(f'new CFI mismatches 0; {dict(counts)}')
