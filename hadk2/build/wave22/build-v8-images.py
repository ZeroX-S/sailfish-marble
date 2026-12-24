#!/usr/bin/env python3
"""Build Wave 22 v8 DTB (ramoops fix), RAM-boot stage2 image, and offline UFS boot_a v8 image."""
from pathlib import Path
import gzip
import hashlib
import json
import runpy
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib

if not __debug__:
    raise SystemExit('assertions required')

W22 = Path(__file__).resolve().parent
WORK = W22.parent
MAIN = WORK.parents[1] / 'platforms/xiaomi/marble-sailfish/mainline'
sys.path.insert(0, str(MAIN / 'release-readiness/integration/trial'))
from transport import read_fdt, read_layout, v4_header, SIZE

pair = runpy.run_path(str(MAIN / 'audio/v9-lifecycle/build-paired-boot.py'))
capsule_mod = runpy.run_path(str(MAIN / 'release-readiness/kernel/transport/capsule.py'))
fit_api = runpy.run_path(str(MAIN / 'build-fit-ram-boot.py'))

PAGE = 4096
OFF = 0x100000
V7_BOOT = WORK / 'release-official-lvm2-hadk2-v7-20261221/boot/boot-marble-7.2.8-hadk2-v7.img'
V7_BOOT_SHA = 'fa939a7299b2217c634dd1154503f2deebaf53f5fa92ed890600286520705dc2'
V7_DTB = WORK / 'wave14b-hadk2-ram/sm8475-xiaomi-marble-hadk2-prod.dtb'
V7_DTB_SHA = 'df417d1247839d77dbc51fa57997951e8771122a3549eb7340eb5b475009b544'


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def compress_kernel(source: bytes) -> bytes:
    if shutil.which('7zz'):
        data = subprocess.run(
            ['7zz', 'a', '-tgzip', '-mx=9', '-mmt=1', '-si', '-so', '-bd', 'payload.gz'],
            input=source, capture_output=True, check=True,
        ).stdout
        assert data[:4] == b'\x1f\x8b\x08\x00'
        data = data[:4] + bytes(4) + data[8:]
    else:
        data = gzip.compress(source, compresslevel=9, mtime=0)
    assert gzip.decompress(data) == source
    return data


def patch_ramoops_dtb(dtb_bytes: bytes) -> bytes:
    """Patch /reserved-memory/ramoops@a7000000 record/pmsg/console sizes from 2M -> 1M in-place."""
    before = read_fdt(dtb_bytes)
    targets = {
        '/reserved-memory/ramoops@a7000000/record-size': (0x200000, 0x100000),
        '/reserved-memory/ramoops@a7000000/pmsg-size': (0x200000, 0x100000),
        '/reserved-memory/ramoops@a7000000/console-size': (0x200000, 0x100000),
    }
    for k, (old_v, _) in targets.items():
        assert bytes(before[k]) == struct.pack('>I', old_v), (k, bytes(before[k]).hex())

    # Use fdtput on a copy so libfdt updates only the 3 uint32 properties cleanly, then verify exact diff.
    with tempfile.TemporaryDirectory() as td:
        p = Path(td) / 'v8.dtb'
        p.write_bytes(dtb_bytes)
        for prop in ('record-size', 'pmsg-size', 'console-size'):
            subprocess.run(
                ['fdtput', '-t', 'x', str(p), '/reserved-memory/ramoops@a7000000', prop, '0x100000'],
                check=True,
            )
        patched = p.read_bytes()

    after = read_fdt(patched)
    assert set(before.keys()) == set(after.keys())
    changed = sorted(k for k in before if bytes(before[k]) != bytes(after[k]))
    assert changed == sorted(targets.keys()), changed
    for k, (_, new_v) in targets.items():
        assert bytes(after[k]) == struct.pack('>I', new_v), k

    # Cross-check with production board validators and canonical dtc output
    fit_api['verify_kgsl_device_tree'](patched, require_model=True)
    fit_api['verify_panel_0b_device_tree'](patched)
    fit_api['verify_rtc_read_at_boot'](patched)

    def canonical(data: bytes) -> str:
        return subprocess.check_output(['dtc', '-q', '-q', '-q', '-s', '-Idtb', '-Odts'], input=data).decode()

    c_old = canonical(dtb_bytes)
    c_new = canonical(patched)
    diffs = [
        (a, b) for a, b in zip(c_old.splitlines(), c_new.splitlines()) if a != b
    ]
    assert len(diffs) == 3, diffs
    for a, b in diffs:
        assert '0x200000' in a and '0x100000' in b, (a, b)
    return patched


def main():
    v7_boot = V7_BOOT.read_bytes()
    assert sha(v7_boot) == V7_BOOT_SHA
    code, loader_dt = capsule_mod['decode'](v7_boot)
    env = dict(e.split(b'=', 1) for e in code.split(b'\0') if b'=' in e)
    fit_bytes = int(env[b'fit_bytes'], 16)
    v7_fit = v7_boot[OFF:OFF + fit_bytes]
    capsule_mod['layout'](code, v7_fit, v7_boot)

    v7_dtb = V7_DTB.read_bytes()
    assert sha(v7_dtb) == V7_DTB_SHA
    v8_dtb = patch_ramoops_dtb(v7_dtb)
    (W22 / 'sm8475-xiaomi-marble-hadk2-v8.dtb').write_bytes(v8_dtb)

    kernel_raw = (W22 / 'Image').read_bytes()
    assert b'Linux version 7.2.8-marble-hadk2 ' in kernel_raw
    kernel_gz = compress_kernel(kernel_raw)

    v7_fields = read_fdt(v7_fit)
    ramdisk_gz = bytes(v7_fields['/images/ramdisk/data'])
    assert sha(bytes(v7_fields['/images/fdt/data'])) == V7_DTB_SHA

    changes = {
        '/images/kernel/data': kernel_gz,
        '/images/kernel/hash-1/value': hashlib.sha256(kernel_gz).digest(),
        '/images/fdt/data': v8_dtb,
        '/images/fdt/hash-1/value': hashlib.sha256(v8_dtb).digest(),
    }
    rebuilt = pair['replace_properties'](v7_fit, changes)
    assert len(rebuilt) <= len(v7_fit), (
        f'new FIT ({len(rebuilt)}) exceeds fixed v7 FIT envelope ({len(v7_fit)})'
    )
    unpadded_len = len(rebuilt)
    # Pad FIT to exact v7 totalsize so U-Boot reads the exact same 8193 blocks
    v8_fit = rebuilt[:4] + struct.pack('>I', len(v7_fit)) + rebuilt[8:] + bytes(len(v7_fit) - unpadded_len)
    assert len(v8_fit) == len(v7_fit)

    after_fit = read_fdt(v8_fit)
    assert set(v7_fields) == set(after_fit)
    assert sorted(k for k in v7_fields if bytes(v7_fields[k]) != bytes(after_fit[k])) == sorted(changes.keys())
    assert gzip.decompress(bytes(after_fit['/images/kernel/data'])) == kernel_raw
    assert bytes(after_fit['/images/ramdisk/data']) == ramdisk_gz
    assert bytes(after_fit['/images/fdt/data']) == v8_dtb

    # 1. Write RAM-boot Stage-2 FIT + Android v4 Stage-2 USB image
    ram_fit_path = W22 / 'stage2-hadk2-v8-ram.fit'
    ram_fit_path.write_bytes(v8_fit)
    assert subprocess.check_output(['fdtget', str(ram_fit_path), '/configurations', 'default'], text=True).strip() == 'marble'
    head = v4_header(len(v8_fit))
    ram_img = head + v8_fit + bytes(SIZE - len(head) - len(v8_fit))
    assert len(ram_img) == SIZE == 33562624
    ram_record, protected = read_layout(ram_img, v8_fit, sha(v8_fit))
    assert ram_record['dt_memory_banks'] == 6 and len(protected) == 118
    ram_img_path = W22 / 'stage2-hadk2-v8-ram.img'
    ram_img_path.write_bytes(ram_img)

    # 2. Write OFFLINE permanent UFS boot_a v8 image (with updated expected_fit_sha in U-Boot)
    old_tag = b'expected_fit_sha=' + sha(v7_fit).encode() + b'\0'
    assert code.count(old_tag) == 1
    idx = code.index(old_tag) + len('expected_fit_sha=')
    mod_code = code[:idx] + sha(v8_fit).encode() + code[idx + 64:]
    payload = gzip.compress(mod_code, mtime=0, compresslevel=9) + loader_dt
    header = v7_boot[:8] + struct.pack('<I', len(payload)) + v7_boot[12:PAGE]
    assert PAGE + len(payload) < OFF
    v8_boot = (header + payload).ljust(OFF, b'\0') + v8_fit.ljust(len(v7_boot) - OFF, b'\0')
    assert len(v8_boot) == len(v7_boot) == 34607104
    assert capsule_mod['decode'](v8_boot) == (mod_code, loader_dt)
    capsule_mod['layout'](mod_code, v8_fit, v8_boot)
    # Tamper & stale-FIT rejection check
    for bad in (v8_fit[:-1] + bytes([v8_fit[-1] ^ 1]), v7_fit):
        try:
            capsule_mod['layout'](mod_code, bad, v8_boot)
        except ValueError as exc:
            assert str(exc) == 'U-Boot digest', exc
        else:
            raise AssertionError('U-Boot accepted tampered/stale FIT!')

    boot_path = W22 / 'boot-marble-7.2.8-hadk2-v8.img'
    boot_path.write_bytes(v8_boot)

    summary = {
        'v8_dtb_sha256': sha(v8_dtb),
        'v8_kernel_raw_sha256': sha(kernel_raw),
        'v8_kernel_gz_bytes': len(kernel_gz),
        'v8_fit_sha256': sha(v8_fit),
        'v8_fit_bytes': len(v8_fit),
        'v8_fit_spare_bytes': len(v7_fit) - unpadded_len,
        'stage2_ram_img_sha256': sha(ram_img),
        'stage2_ram_img_bytes': len(ram_img),
        'boot_v8_img_sha256': sha(v8_boot),
        'boot_v8_img_bytes': len(v8_boot),
        'dt_memory_banks': ram_record['dt_memory_banks'],
        'protected_properties': len(protected),
        'tamper_checks_passed': 2,
    }
    (W22 / 'v8-images-verified.json').write_text(json.dumps(summary, indent=2) + '\n')
    print(json.dumps(summary, indent=2))


if __name__ == '__main__':
    main()
