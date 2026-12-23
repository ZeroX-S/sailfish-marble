#!/usr/bin/env python3
"""Validate the exact paired DT/loader update and reject incorrect baselines."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import zlib

p = argparse.ArgumentParser()
p.add_argument('baseline', type=Path)
p.add_argument('candidate', type=Path)
p.add_argument('output', type=Path)
a = p.parse_args()
here = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('paired_boot_builder', here / 'build-paired-boot.py')
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)
old, new = a.baseline.read_bytes(), (a.candidate / 'boot-audio-v9.img').read_bytes()
assert hashlib.sha256(old).hexdigest() == builder.OLD_BOOT_SHA
assert len(old) == len(new) == 34607104


def split(data):
    size, = struct.unpack_from('<I', data, 8)
    decoder = zlib.decompressobj(31)
    binary = decoder.decompress(data[4096:4096 + size])
    assert decoder.eof
    length, = struct.unpack_from('>I', data, builder.FIT_OFFSET + 4)
    fit = data[builder.FIT_OFFSET:builder.FIT_OFFSET + length]
    return binary, decoder.unused_data, {key: bytes(value) for key, value in builder.properties(fit).items()}


old_binary, old_loader_dt, old_fit = split(old)
new_binary, new_loader_dt, new_fit = split(new)
assert old_loader_dt == new_loader_dt
assert old_fit.keys() == new_fit.keys()
changed_fit = {key for key in old_fit if old_fit[key] != new_fit[key]}
assert changed_fit == {'/images/fdt/data', '/images/fdt/hash-1/value'}
before = {key: bytes(value) for key, value in builder.properties(old_fit['/images/fdt/data']).items()}
after = {key: bytes(value) for key, value in builder.properties(new_fit['/images/fdt/data']).items()}
for key in ['/chosen/bootargs', '/memory@a00000000/reg', '/sound/spksw-gpios']:
    if key in before:
        assert after[key] == before[key]
top = '/soc@0/geniqup@8c0000/i2c@880000/audio-codec@34'
bottom = top[:-2] + '35'
controller = '/soc@0/pinctrl@f100000'
tlmm, = struct.unpack('>I', before[controller + '/phandle'])
for node, reset, irq in [(top, 1, 88), (bottom, 120, 63)]:
    assert after[node + '/reset-gpios'] == struct.pack('>3I', tlmm, reset, 0)
    assert after[node + '/irq-gpios'] == struct.pack('>3I', tlmm, irq, 0)
    assert after[node + '/pinctrl-names'] == b'default\0sleep\0'
assert all('speaker-top-reset-hog/' not in key and 'speaker-bottom-reset-hog/' not in key for key in after)
groups = 1


def reject(callback):
    global groups
    try:
        callback()
    except (ValueError, AssertionError, KeyError):
        groups += 1
    else:
        raise AssertionError('invalid input was accepted')


with tempfile.TemporaryDirectory(prefix='marble-paired-boot-gates.') as temporary:
    temporary = Path(temporary)
    damaged = bytearray(old)
    damaged[-1] ^= 1
    file = temporary / 'wrong-baseline.img'
    file.write_bytes(damaged)
    reject(lambda: builder.build(file, temporary / 'must-not-be-created'))
    assert not (temporary / 'must-not-be-created').exists()
    reject(lambda: builder.build(a.baseline, a.candidate))
    for label, key, value in [
        ('wrong-top-I2C', top + '/reg', struct.pack('>I', 0x36)),
        ('wrong-bottom-I2C', bottom + '/reg', struct.pack('>I', 0x34)),
        ('wrong-switch-GPIO', '/sound/spksw-gpios', struct.pack('>3I', tlmm, 51, 0)),
        ('wrong-top-reset-hog', controller + '/speaker-top-reset-hog/gpios', struct.pack('>2I', 2, 0)),
        ('wrong-bottom-reset-hog', controller + '/speaker-bottom-reset-hog/gpios', struct.pack('>2I', 119, 0)),
    ]:
        work = temporary / label
        work.mkdir()
        bad = builder.replace_properties(old_fit['/images/fdt/data'], {key: value})
        reject(lambda bad=bad, work=work: builder.dt_resources(bad, work))
    work = temporary / 'already-paired'
    work.mkdir()
    reject(lambda: builder.dt_resources(new_fit['/images/fdt/data'], work))
    work = temporary / 'missing-hog'
    work.mkdir()
    tree = work / 'input.dtb'
    tree.write_bytes(old_fit['/images/fdt/data'])
    subprocess.run(['fdtput', '-r', str(tree), controller + '/speaker-top-reset-hog'], check=True)
    reject(lambda: builder.dt_resources(tree.read_bytes(), work))
    reject(lambda: builder.replace_properties(old_fit['/images/fdt/data'], {'/not-a-property': b'x'}))
result = {'state': 'pass', 'groups': groups,
          'exact_resource_pairs': 'reset1/120; IRQ88/63; active-high GPIO descriptors; default/sleep; no old hogs',
          'preserved': 'kernel, initrd, loader board DT, loader code outside two same-length FIT env fields, UFS geometry, sound switch',
          'negative_gates': 'wrong baseline, existing output, wrong I2C addresses, switch GPIO, reset hog pins, missing hog, repeated patch, absent property',
          'new_boot_sha256': hashlib.sha256(new).hexdigest(),
          'source_sha256': hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
          'builder_sha256': hashlib.sha256((here / 'build-paired-boot.py').read_bytes()).hexdigest(),
          'phone_writes': 0}
a.output.write_text(json.dumps(result, indent=2) + '\n')
print('paired_boot_gates=ready|groups=' + str(groups) + '|identity_and_resource_rejection=pass|kernel_initrd_and_loader_code=preserved|phone_writes=0')
