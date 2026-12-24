#!/usr/bin/env python3
"""Build Wave 23 v9 DTBs (va_macro DMIC rate + oops=panic + audit=0 + deep-sleep bootargs),
RAM-boot Stage-2 images (primary + fallback), and offline permanent boot_a v9 candidate."""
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

if not __debug__:
    raise SystemExit('assertions required')

W23 = Path(__file__).resolve().parent
WORK = W23.parent
W22 = WORK / 'wave22-pcie-s2idle-wow'
MAIN = WORK.parents[1] / 'platforms/xiaomi/marble-sailfish/mainline'
sys.path.insert(0, str(MAIN / 'release-readiness/integration/trial'))
from transport import read_fdt, read_layout, v4_header, SIZE

pair = runpy.run_path(str(MAIN / 'audio/v9-lifecycle/build-paired-boot.py'))
capsule_mod = runpy.run_path(str(MAIN / 'release-readiness/kernel/transport/capsule.py'))
fit_api = runpy.run_path(str(MAIN / 'build-fit-ram-boot.py'))

PAGE = 4096
OFF = 0x100000
V8_BOOT = W22 / 'boot-marble-7.2.8-hadk2-v8.img'
V8_DTB = W22 / 'sm8475-xiaomi-marble-hadk2-v8.dtb'
V9_IMAGE = W23 / 'Image-v9'

DROP_FLAGS = ('clk_ignore_unused', 'pd_ignore_unused', 'regulator_ignore_unused')
ADD_FLAGS = ('oops=panic', 'audit=0')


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


def transform_bootargs(old_args: str, drop_ignore_unused: bool) -> str:
    tokens = old_args.split()
    out = []
    inserted = False
    for tok in tokens:
        if drop_ignore_unused and tok in DROP_FLAGS:
            continue
        out.append(tok)
        if tok == 'panic=10' and not inserted:
            for extra in ADD_FLAGS:
                if extra not in tokens:
                    out.append(extra)
            inserted = True
    assert inserted, 'panic=10 anchor not found in bootargs'
    for extra in ADD_FLAGS:
        assert extra in out
    if drop_ignore_unused:
        for flag in DROP_FLAGS:
            assert flag not in out
    return ' '.join(out)


def patch_v9_dtb(v8_dtb: bytes, drop_ignore_unused: bool) -> tuple[bytes, str]:
    before = read_fdt(v8_dtb)
    old_args = bytes(before['/chosen/bootargs']).rstrip(b'\0').decode()
    new_args = transform_bootargs(old_args, drop_ignore_unused=drop_ignore_unused)

    # Confirm va_macro node exists and lacks qcom,dmic-sample-rate
    assert '/soc@0/codec@33f0000/compatible' in before
    assert bytes(before['/soc@0/codec@33f0000/compatible']) == b'qcom,sm8450-lpass-va-macro\0'
    assert '/soc@0/codec@33f0000/qcom,dmic-sample-rate' not in before

    with tempfile.TemporaryDirectory() as td:
        p = Path(td) / 'v9.dtb'
        p.write_bytes(v8_dtb)
        subprocess.run(
            ['fdtput', '-t', 'x', str(p), '/soc@0/codec@33f0000', 'qcom,dmic-sample-rate', '0x927c0'],
            check=True,
        )
        subprocess.run(
            ['fdtput', '-t', 's', str(p), '/chosen', 'bootargs', new_args],
            check=True,
        )
        patched = p.read_bytes()

    after = read_fdt(patched)
    added = sorted(set(after) - set(before))
    removed = sorted(set(before) - set(after))
    changed = sorted(k for k in (set(before) & set(after)) if bytes(before[k]) != bytes(after[k]))
    assert added == ['/soc@0/codec@33f0000/qcom,dmic-sample-rate'], added
    assert removed == [], removed
    assert changed == ['/chosen/bootargs'], changed
    assert bytes(after['/soc@0/codec@33f0000/qcom,dmic-sample-rate']) == struct.pack('>I', 600000)
    assert bytes(after['/chosen/bootargs']).rstrip(b'\0').decode() == new_args

    # Confirm ramoops@a7000000 1M/1M/1M preserved
    for prop in ('record-size', 'pmsg-size', 'console-size'):
        assert bytes(after[f'/reserved-memory/ramoops@a7000000/{prop}']) == struct.pack('>I', 0x100000)

    # Run all production board validators
    fit_api['verify_kgsl_device_tree'](patched, require_model=True)
    fit_api['verify_panel_0b_device_tree'](patched)
    fit_api['verify_rtc_read_at_boot'](patched)
    return patched, new_args


def build_fit_and_ram(v8_fit: bytes, v8_fields: dict, kernel_raw: bytes, kernel_gz: bytes,
                      dtb_bytes: bytes, fit_out: Path, img_out: Path) -> tuple[bytes, bytes, int, dict]:
    changes = {
        '/images/kernel/data': kernel_gz,
        '/images/kernel/hash-1/value': hashlib.sha256(kernel_gz).digest(),
        '/images/fdt/data': dtb_bytes,
        '/images/fdt/hash-1/value': hashlib.sha256(dtb_bytes).digest(),
    }
    rebuilt = pair['replace_properties'](v8_fit, changes)
    assert len(rebuilt) <= len(v8_fit), f'FIT overflow: {len(rebuilt)} > {len(v8_fit)}'
    unpadded_len = len(rebuilt)
    padded_fit = rebuilt[:4] + struct.pack('>I', len(v8_fit)) + rebuilt[8:] + bytes(len(v8_fit) - unpadded_len)
    assert len(padded_fit) == len(v8_fit)

    after_fit = read_fdt(padded_fit)
    assert set(v8_fields) == set(after_fit)
    assert gzip.decompress(bytes(after_fit['/images/kernel/data'])) == kernel_raw
    assert bytes(after_fit['/images/fdt/data']) == dtb_bytes

    fit_out.write_bytes(padded_fit)
    assert subprocess.check_output(['fdtget', str(fit_out), '/configurations', 'default'], text=True).strip() == 'marble'
    head = v4_header(len(padded_fit))
    ram_img = head + padded_fit + bytes(SIZE - len(head) - len(padded_fit))
    assert len(ram_img) == SIZE == 33562624
    ram_record, protected = read_layout(ram_img, padded_fit, sha(padded_fit))
    assert ram_record['dt_memory_banks'] == 6 and len(protected) == 118
    img_out.write_bytes(ram_img)
    return padded_fit, ram_img, len(v8_fit) - unpadded_len, ram_record


def patch_uboot_bootargs(code: bytes, new_args: str) -> bytes:
    """Replace U-Boot default env bootargs= in-place at exact same length (space-padded before NUL)."""
    prefix = b'bootargs='
    idx = code.index(prefix)
    end = code.index(b'\0', idx)
    old_entry = code[idx:end]
    new_raw = prefix + new_args.encode('ascii')
    assert len(new_raw) <= len(old_entry), (
        f'new bootargs ({len(new_raw)}) longer than U-Boot slot ({len(old_entry)})'
    )
    # Pad with ASCII spaces (NEVER NUL, which would terminate U-Boot default env before bootcmd!)
    padded = new_raw + b' ' * (len(old_entry) - len(new_raw))
    assert len(padded) == len(old_entry)
    assert b'\0' not in padded
    mod = code[:idx] + padded + code[end:]
    assert len(mod) == len(code)
    assert mod[end:end + 9] == b'\0bootcmd='
    return mod


def main():
    v8_boot = V8_BOOT.read_bytes()
    code, loader_dt = capsule_mod['decode'](v8_boot)
    env = dict(e.split(b'=', 1) for e in code.split(b'\0') if b'=' in e)
    fit_bytes = int(env[b'fit_bytes'], 16)
    v8_fit = v8_boot[OFF:OFF + fit_bytes]
    capsule_mod['layout'](code, v8_fit, v8_boot)
    v8_fields = read_fdt(v8_fit)

    v8_dtb = V8_DTB.read_bytes()
    v9_dtb, v9_args = patch_v9_dtb(v8_dtb, drop_ignore_unused=True)
    v9_fb_dtb, v9_fb_args = patch_v9_dtb(v8_dtb, drop_ignore_unused=False)

    (W23 / 'sm8475-xiaomi-marble-hadk2-v9.dtb').write_bytes(v9_dtb)
    (W23 / 'sm8475-xiaomi-marble-hadk2-v9-fallback.dtb').write_bytes(v9_fb_dtb)

    kernel_raw = V9_IMAGE.read_bytes()
    assert b'Linux version 7.2.8-marble-hadk2 ' in kernel_raw
    kernel_gz = compress_kernel(kernel_raw)

    # 1. Primary RAM-boot image (deep-sleep bootargs: no *_ignore_unused, +oops=panic +audit=0)
    v9_fit, v9_ram, v9_spare, v9_rec = build_fit_and_ram(
        v8_fit, v8_fields, kernel_raw, kernel_gz, v9_dtb,
        W23 / 'stage2-hadk2-v9-ram.fit',
        W23 / 'stage2-hadk2-v9-ram.img',
    )

    # 2. Fallback RAM-boot image (keeps *_ignore_unused, +oops=panic +audit=0, for bisect only)
    v9_fb_fit, v9_fb_ram, v9_fb_spare, _ = build_fit_and_ram(
        v8_fit, v8_fields, kernel_raw, kernel_gz, v9_fb_dtb,
        W23 / 'stage2-hadk2-v9-fallback-ram.fit',
        W23 / 'stage2-hadk2-v9-fallback-ram.img',
    )

    # 3. Offline permanent UFS boot_a v9 candidate (matches primary v9 FIT + U-Boot bootargs)
    old_tag = b'expected_fit_sha=' + sha(v8_fit).encode() + b'\0'
    assert code.count(old_tag) == 1
    idx = code.index(old_tag) + len('expected_fit_sha=')
    mod_code = code[:idx] + sha(v9_fit).encode() + code[idx + 64:]
    mod_code = patch_uboot_bootargs(mod_code, v9_args)

    payload = gzip.compress(mod_code, mtime=0, compresslevel=9) + loader_dt
    header = v8_boot[:8] + struct.pack('<I', len(payload)) + v8_boot[12:PAGE]
    assert PAGE + len(payload) < OFF
    v9_boot = (header + payload).ljust(OFF, b'\0') + v9_fit.ljust(len(v8_boot) - OFF, b'\0')
    assert len(v9_boot) == len(v8_boot) == 34607104
    assert capsule_mod['decode'](v9_boot) == (mod_code, loader_dt)
    capsule_mod['layout'](mod_code, v9_fit, v9_boot)

    # Tamper & stale FIT rejection checks
    for bad in (v9_fit[:-1] + bytes([v9_fit[-1] ^ 1]), v8_fit):
        try:
            capsule_mod['layout'](mod_code, bad, v9_boot)
        except ValueError as exc:
            assert str(exc) == 'U-Boot digest', exc
        else:
            raise AssertionError('U-Boot accepted tampered/stale FIT!')

    boot_path = W23 / 'boot-marble-7.2.8-hadk2-v9.img'
    boot_path.write_bytes(v9_boot)

    summary = {
        'v9_dtb_sha256': sha(v9_dtb),
        'v9_fallback_dtb_sha256': sha(v9_fb_dtb),
        'v9_bootargs': v9_args,
        'v9_fallback_bootargs': v9_fb_args,
        'v9_kernel_raw_sha256': sha(kernel_raw),
        'v9_kernel_gz_bytes': len(kernel_gz),
        'v9_fit_sha256': sha(v9_fit),
        'v9_fit_spare_bytes': v9_spare,
        'stage2_v9_ram_img_sha256': sha(v9_ram),
        'stage2_v9_fallback_ram_img_sha256': sha(v9_fb_ram),
        'boot_v9_img_sha256': sha(v9_boot),
        'boot_v9_img_bytes': len(v9_boot),
        'dt_memory_banks': v9_rec['dt_memory_banks'],
        'tamper_checks_passed': 2,
    }
    (W23 / 'v9-images-verified.json').write_text(json.dumps(summary, indent=2) + '\n')
    print(json.dumps(summary, indent=2))


if __name__ == '__main__':
    main()
