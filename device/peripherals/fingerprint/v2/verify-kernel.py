"""Verify the only v2 module against the paired kernel and combined baseline."""
from pathlib import Path
import hashlib
import re
import runpy
import shutil
import subprocess

w = Path('/var/lib/marble-hadk/build-fingerprint-v2')
rel = '5.10.245-gki-g992742f9cdcc'
base = w.parent / 'build-modem-gnss/acceptance'
v1 = w.parent / 'build-fingerprint'
kernel = w.parent / 'marble-core-pidns'
pack = w / 'release'
tree = Path('lib/modules') / rel
only, = (pack / 'payload').rglob('*.ko')
assert only.relative_to(pack / 'payload') == tree / 'extra/marble/goodix_tee.ko'
sha = hashlib.sha256(only.read_bytes()).hexdigest()
assert sha == 'e05f5804b0210449861d6deb06c014ab2a64a7b4ea1709a76df39b802cc9511a'
def read(*args):
    return subprocess.check_output(args, text=True).strip()
magic = read('modinfo', '-F', 'vermagic', only)
assert magic == rel + ' SMP preempt mod_unload modversions aarch64'
assert read('modinfo', '-F', 'name', only) == 'goodix_tee'
exports = {}
for line in (v1 / 'effective.symvers').read_text().splitlines():
    crc, name, *_ = line.split()
    assert exports.setdefault(name, line).split()[0] == crc
imports = read('modprobe', '--show-modversions', only).splitlines()
assert imports
tables = []
for line in imports:
    crc, name = line.split()
    assert exports[name].split()[0] == crc
    tables.append(exports[name])
(pack / 'goodix.symvers').write_text('\n'.join(tables) + '\n')

cfi = runpy.run_path(str(w.parent/'build-peripherals-p1p2/verify-p1p2.py'))['cfi']
counts = cfi(only)
assert counts == (10, 26, 14)
cmds = (v1/'paired/drivers/input/fingerprint/goodix_tee').glob('.*.o.cmd')
compile_lines = [p.read_text().splitlines()[0] for p in cmds if p.name in
                 ('.gf_spi.o.cmd', '.netlink.o.cmd', '.platform.o.cmd')]
assert len(compile_lines) == 3 and all(' -flto ' in c and ' -fsanitize=cfi ' in c for c in compile_lines)
root = w / 'kernel-check'
shutil.copytree(base/tree, root/tree, dirs_exist_ok=True)
shutil.copy2(only, root / only.relative_to(pack/'payload'))
assert len(list((root/tree).rglob('*.ko'))) == 227
for flag, table in [('-F', kernel/'System.map'), ('-E', v1/'effective.symvers')]:
    output = subprocess.check_output(['depmod','-b',root,'-ae',flag,table,rel], stderr=subprocess.STDOUT)
    assert output == b'', output
print('goodix_tee.ko sha256', sha)
print('vermagic', magic)
print(len(imports), 'CRC matches; 3 full-LTO/CFI compile commands')
print('CFI entries=%d relocations=%d type-check bases=%d' % counts)
print('227-module depmod -ae -F System.map and -ae -E effective.symvers: silent')
print('CFI gate scope: 1/1 delivered module')
(pack/'KERNEL-GATE').write_text('PASS\n')
print('KERNEL-GATE=PASS')
