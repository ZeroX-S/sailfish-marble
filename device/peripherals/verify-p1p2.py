#!/usr/bin/env python3
"""Run in the isolated Lima work directory after staging the deliverable."""
from collections import Counter
import hashlib
from pathlib import Path
import re
import shutil
import struct
import subprocess

WORK = Path('/var/lib/marble-hadk/build-peripherals-p1p2')
KERNEL = WORK.parent / 'marble-core-pidns'
REL = '5.10.245-gki-g992742f9cdcc'
MAGIC = REL + ' SMP preempt mod_unload modversions aarch64'
PACK = WORK / 'pack'
TREE = Path('lib/modules') / REL
EXTRA = TREE / 'extra/marble'


def command(*args, cwd=WORK):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def check(ok, why):
    if not ok:
        raise ValueError(str(why))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def cfi(path):
    """Check executable entry bytes, type-check bases and allocated pointer relocations."""
    blob = path.read_bytes()
    check(blob[:6] == b'\x7fELF\x02\x01' and struct.unpack_from('<H', blob, 18)[0] == 183, path)
    shoff = struct.unpack_from('<Q', blob, 40)[0]
    entsize, count, names = struct.unpack_from('<HHH', blob, 58)
    sections = [struct.unpack_from('<IIQQQQIIQQ', blob, shoff + i * entsize) for i in range(count)]

    def data(s):
        return blob[s[4]:s[4] + s[5]]

    def string(table, index):
        return table[index:table.index(b'\0', index)].decode()

    byname = {string(data(sections[names]), s[0]): i for i, s in enumerate(sections)}
    ti = byname['.text']
    symtab = sections[byname['.symtab']]
    strs = data(sections[symtab[6]])
    symbols = list(struct.iter_unpack('<IBBHQQ', data(symtab)))
    named = {string(strs, s[0]): s for s in symbols}
    start, end = (named[n][4] for n in ('__cfi_jt_start', '__cfi_jt_end'))
    checker = named['__cfi_check']
    check(checker[3] == ti and checker[4] == 0 and sections[ti][8] >= 4096, (path, 'CFI page'))
    code = data(sections[ti])
    entries = set()
    # The linker can leave a 4-byte padding word before the first aligned BTI.
    for addr in range((start + 7) & ~7, end, 8):
        bti, branch = struct.unpack_from('<II', code, addr)
        check(bti == 0xd503245f and branch & 0xfc000000 == 0x14000000, (path, 'BTI/B entry', hex(addr)))
        entries.add(addr)
    for n, _, _, si, value, _ in symbols:
        if string(strs, n).endswith('.cfi_jt'):
            check(si == ti and value in entries, (path, string(strs, n), hex(value)))
    references = checks = 0
    for s in sections:
        if s[1] != 4 or not (sections[s[7]][2] & 2):  # SHT_RELA for an allocated section
            continue
        for off, info, addend in struct.iter_unpack('<QQq', data(s)):
            ref = symbols[info >> 32]
            addr = ref[4] + addend
            if ref[3] != ti or not start <= addr < end:
                continue
            # ABS64, PREL32, ADRP and ADD are function pointers, exports and CFI bases.
            if info & 0xffffffff not in (257, 261, 275, 277):
                continue
            check(addr in entries, (path, 'interior CFI target', hex(addr), hex(off)))
            references += 1
            checks += s[7] == ti and off < checker[5]
    check(entries and references and checks, (path, 'missing type-check or pointer evidence'))
    return len(entries), references, checks


def main():
    base = sorted((WORK / 'base' / EXTRA).glob('*.ko'))
    new = sorted((PACK / 'payload' / EXTRA).glob('*.ko'))
    built = [p for folder in ('audio-kernel', 'companions') for p in (WORK / folder).rglob('*.ko')]
    check(len(base) == 159 and len(new) == len(built) == 48, 'module inventory')
    hashes = {p.name: digest(p) for p in built}
    check(all(hashes.get(p.name) == digest(p) for p in new), 'build/payload mismatch')
    # depmod cannot validate the name-based ASoC links selected by the board DT.
    machine = (PACK / 'payload' / EXTRA / 'machine_dlkm.ko').read_bytes()
    btfm = (PACK / 'payload' / EXTRA / 'bt_fm_slim.ko').read_bytes()
    for name in (b'btfmslim_slave', b'btfm_bt_sco_a2dp_slim_rx', b'btfm_bt_sco_slim_tx'):
        check(name + b'\0' in machine and name + b'\0' in btfm, ('SLIMbus component/DAI', name))
    for addr in ('34', '35'):
        for name in (f'aw882xx_smartpa.2-00{addr}', f'aw882xx-aif-2-{addr}'):
            check(name.encode() + b'\0' in machine, ('Marble tertiary TDM component/DAI', name))
    check(command('cat', KERNEL / 'include/config/kernel.release') == REL, 'kernel release')
    for folder, log in [('audio-kernel', 'build-audio.log'), ('companions', 'build-companions.log')]:
        check(re.search(r'^\+ make .*O=/work/marble-core-pidns .*CONFIG_LTO_CLANG_THIN= ', (WORK / log).read_text(), re.M), log)
        cmds = [c.read_text() for c in (WORK / folder).rglob('.*.o.cmd')]
        cc = [s.splitlines()[0] for s in cmds if re.search(r'\bclang\b.* -c -o ', s.splitlines()[0]) and '.mod.o ' not in s.splitlines()[0]]
        check(cc and all(' -flto ' in s and ' -fsanitize=cfi ' in s and '-flto=thin' not in s for s in cc), (folder, 'compiler flags'))
        print(f'{folder} verified {len(cc)} full-LTO CFI compiler commands', flush=True)

    names = Counter(command('modinfo', '-F', 'name', p).replace('-', '_') for p in base + new)
    check(max(names.values()) == 1, 'duplicate internal module name')
    import json
    manifest_map = set()
    for root, files in [(WORK / 'base', ('adspr.jsn', 'adspua.jsn')), (PACK / 'payload', ('slpir.jsn', 'slpius.jsn'))]:
        for file in files:
            doc = json.loads((root / 'lib/firmware' / file).read_text())
            domain = doc['sr_domain']
            for service in doc['sr_service']:
                manifest_map.add((service['provider'] + '/' + service['service'],
                                  '/'.join(domain[k] for k in ('soc', 'domain', 'subdomain')),
                                  str(domain['qmi_instance_id'])))
    compiled_map = set(re.findall(r'\{ "([^"]+)", "([^"]+)", (\d+) \}', (WORK / 'companions/marble-pd-mapper.c').read_text()))
    check(compiled_map == manifest_map, 'protection domain map differs from firmware')
    crcs = {}
    tables = [KERNEL / 'Module.symvers', WORK / 'audio-kernel/Module.symvers', WORK / 'companions/Module.symvers',
              WORK.parent / 'marble-display-work/modules-v2/qcom/opensource/mmrm-driver/Module.symvers',
              WORK.parent / 'marble-display-work/modules-v2/qcom/opensource/display-drivers/msm/Module.symvers']
    for table in tables:
        for line in table.read_text().splitlines():
            crc, name, *_ = line.split()
            crc = int(crc, 16)
            check(name not in crcs or crcs[name] == crc, (name, table))
            crcs[name] = crc
    counts = Counter()
    for mod in base + new:
        check(command('modinfo', '-F', 'vermagic', mod) == MAGIC, (mod, 'vermagic'))
        imports = command('modprobe', '--show-modversions', mod).splitlines()
        check(imports, mod)
        for row in imports:
            crc, sym = row.split()
            check(crcs.get(sym) == int(crc, 16), (mod.name, sym, crc))
        counts['base CRCs' if mod in base else 'new CRCs'] += len(imports)
        if mod in new:
            entries, refs, checks = cfi(mod)
            counts.update({'CFI entries': entries, 'CFI relocations': refs, 'CFI check bases': checks})
    combined = WORK / 'verified-combined'
    if combined.exists():
        shutil.rmtree(combined)
    shutil.copytree(WORK / 'base/lib/modules', combined / 'lib/modules')
    for mod in new:
        shutil.copy2(mod, combined / EXTRA / mod.name)
    effective = WORK / 'effective.symvers'
    effective.write_text(''.join(table.read_text() for table in tables))
    for opt, file in [('-F', KERNEL / 'System.map'), ('-E', effective)]:
        p = subprocess.run(['depmod', '-b', combined, '-a', '-e', opt, file, REL], capture_output=True, text=True)
        check(p.returncode == 0 and not (p.stdout + p.stderr).strip(), (p.stdout, p.stderr))
    for mod in new:
        command('modprobe', '-d', combined, '-S', REL, '--show-depends', mod.stem)
    print(f'combined modules {len(base)} + {len(new)}; name collisions 0; depmod -F/-E diagnostics 0; CRC mismatches/missing 0; {dict(counts)}')
    for p in [PACK/'install-peripherals-p1p2.sh', *(PACK/'payload').rglob('*')]:
        if p.is_file() and p.open('rb').read(9).startswith(b'#!/bin/sh'):
            command('sh', '-n', p)
    for p in (WORK / 'sources/device/peripherals').glob('**/*.sh'):
        first = p.open().readline()
        if 'bash' in first:
            command('bash', '-n', p)
        else:
            command('sh', '-n', p)
    checks = command('sha256sum', '-c', 'SHA256SUMS', cwd=PACK).splitlines()
    check(all(s.endswith(': OK') for s in checks), 'manifest')
    command('busybox', 'sh', PACK/'install-peripherals-p1p2.sh', '--root', WORK/'fixture', '--dry-run', '--enable-audio')
    print(f'Install dry run with BusyBox ash passed; {len(checks)} SHA256SUMS entries passed')


if __name__ == '__main__':
    main()
