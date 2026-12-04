"""Run on the Lima build inputs and the copied 226-module baseline."""
from pathlib import Path
from collections import Counter
import hashlib
import re
import runpy
import shutil
import subprocess

work = Path('/var/lib/marble-hadk/build-fingerprint')
old = work.parent / 'build-modem-gnss'
kernel = work.parent / 'marble-core-pidns'
release = '5.10.245-gki-g992742f9cdcc'
tree = Path('lib/modules') / release
root = work / 'merged-227'
source = old / 'acceptance'
shutil.copytree(source / tree, root / tree, dirs_exist_ok=True)
objects = work / 'paired/drivers/input/fingerprint/goodix_tee'
module = objects / 'goodix_tee.ko'
staged = root / tree / 'extra/marble/goodix_tee.ko'
shutil.copyfile(module, staged)
def run(*args):
    return subprocess.check_output(args, text=True).strip()
def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
base = list((source / tree).rglob('*.ko'))
assert Counter(map(digest,base)) == Counter(map(digest,(old / 'combined' / tree).rglob('*.ko')))
files = sorted((root / tree).rglob('*.ko'))
assert len(base) == 226 and len(files) == 227
assert Counter(map(digest, files)) == Counter(map(digest, base + [module]))
with (work / 'release/BASE-SHA256SUMS').open('w') as out:
    for p in sorted(base):
        print(digest(p), ' ' + str(p.relative_to(source)), file=out)
effective = work / 'effective.symvers'
shutil.copyfile(old / 'effective.symvers', effective)
exports = {}
for line in effective.read_text().splitlines():
    crc, name, *_ = line.split()
    assert exports.setdefault(name, int(crc, 16)) == int(crc, 16)
imports = 0
names = set()
for p in files:
    assert run('modinfo', '-F', 'vermagic', p) == release + ' SMP preempt mod_unload modversions aarch64'
    name = run('modinfo', '-F', 'name', p)
    assert name not in names
    names.add(name)
    versions = run('modprobe', '--show-modversions', p).splitlines()
    assert versions
    for line in versions:
        crc, symbol = line.split()
        assert exports[symbol] == int(crc, 16), (p, symbol)
    imports += len(versions)
for flag, path in [('-F', kernel/'System.map'), ('-E', effective)]:
    assert not subprocess.check_output(['depmod', '-b', root, '-ae', flag, path, release],
                                       stderr=subprocess.STDOUT)
print(f'{len(files)} modules verified, {imports} versioned imports, 0 mismatches; both depmod passes silent')
cc = [p.read_text().splitlines()[0] for p in objects.glob('.*.o.cmd')]
cc = [c for c in cc if re.search(r'\bclang\b.* -c -o ', c) and '.mod.o ' not in c]
assert len(cc) == 3 and all(' -flto ' in c and ' -fsanitize=cfi ' in c and '-flto=thin' not in c for c in cc)
cfi = runpy.run_path(str(work.parent/'build-peripherals-p1p2/verify-p1p2.py'))['cfi']
print('goodix_tee: CFI entries, pointer relocations, type-check bases:', *cfi(staged))
print('goodix_tee:', run('modinfo', '-F', 'vermagic', staged))
for name in ('qseecom_mod','smcinvoke_mod','goodix_tee'):
    print(name, run('modprobe','-d',root,'-S',release,'--show-depends',name).replace(str(root), ''))
print('goodix_tee undefined references:')
print(run('nm','-u',staged))


# Apply the same CFI criteria to the pinned modules, including the inherited base.
# A schema-only export has no callable CFI entry. Verify its exact text symbols.
failed = []
for p in files:
    if p.name == 'heap_mem_ext_v01.ko':
        code = {row[2]: int(row[0],16) for line in run('nm','-n',p).splitlines()
                if len(row := line.split()) == 3 and row[1] in 'tTwW'}
        assert set(code) == {'__cfi_check', '__cfi_check_fail', '__cfi_jt_start', '__cfi_jt_end'}
        assert code['__cfi_jt_start'] == code['__cfi_jt_end']
        continue
    try:
        cfi(p)
    except ValueError as error:
        print('CFI check failed:', p.name, str(error).replace(str(p), p.name))
        failed.append(p.name)
decision = 'HOLD' if failed else 'PASS'
(work/'release/KERNEL-GATE').write_text(decision+'\n')
print(f'{len(files)} CFI checks; {len(failed)} modules failed; disposition {decision}')
raise SystemExit(bool(failed))
