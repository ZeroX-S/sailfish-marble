#!/usr/bin/env python3
"""Build a read-only rescue for stage two of a verified U-Boot RAM session.

The Android-v2 output must never be sent directly to the OEM UEFI fastboot.
"""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import stat
import struct
import subprocess
import uuid

from repack_marble_fit import HERE, load

PAGE = 4096
FIT_SHA = '6b1400de5225bffa94c155e8cb16402439c452b254755cf77bfd4ae9cb3fc18d'
WATCHDOG_SHA = 'a955a7996a6ef77a789dde3168d3291d8d8c1593988e47d020ec039e712c264e'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def newc_entries(data):
    pos, entries = 0, {}
    while True:
        start = pos
        assert data[pos:pos + 6] == b'070701'
        fields = [int(data[pos + 6 + i * 8:pos + 14 + i * 8], 16) for i in range(13)]
        name = data[pos + 110:pos + 110 + fields[11] - 1].decode()
        assert data[pos + 110 + fields[11] - 1] == 0
        pos = (pos + 110 + fields[11] + 3) & ~3
        body = data[pos:pos + fields[6]]
        pos = (pos + fields[6] + 3) & ~3
        if name == 'TRAILER!!!':
            return entries, start
        assert not name.startswith('/') and '..' not in Path(name).parts and name not in entries
        entries[name] = (fields, body)


def newc_file(name, data, mode, inode):
    encoded = name.encode() + b'\0'
    fields = [inode, stat.S_IFREG | mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(encoded), 0]
    header = b'070701' + ''.join(f'{v:08x}' for v in fields).encode() + encoded
    return header + bytes((-len(header)) % 4) + data + bytes((-len(data)) % 4)


def padded(data):
    return data + bytes((-len(data)) % PAGE)


p = argparse.ArgumentParser(description=__doc__)
p.add_argument('fit', type=Path)
p.add_argument('host_key', type=Path, help='private per-run Dropbear host key; never printed')
p.add_argument('authorized_public_key', type=Path)
p.add_argument('watchdog_module', type=Path, help='accepted 7.2.8 qcom-wdt.ko')
p.add_argument('output', type=Path, help='new directory')
p.add_argument('--fdtput', default='fdtput')
a = p.parse_args()
fit_data = a.fit.read_bytes()
assert sha(fit_data) == FIT_SHA
parse = load(HERE / 'build-fit-ram-boot.py').fit_properties
fit = parse(fit_data)
parts = {}
for name in ['kernel', 'ramdisk', 'fdt']:
    prefix = '/images/' + name + '/'
    parts[name] = bytes(fit[prefix + 'data'])
    assert bytes(fit[prefix + 'hash-1/value']) == hashlib.sha256(parts[name]).digest()
original_tree = {k: bytes(v) for k, v in parse(parts['fdt']).items()}
old_cpio = gzip.decompress(parts['ramdisk'])
old_entries, trailer = newc_entries(old_cpio)
assert old_entries['root/.ssh/authorized_keys'][1].strip() == a.authorized_public_key.read_bytes().strip()
assert old_entries['root/.ssh/authorized_keys'][0][1] & 0o777 == 0o600
assert 'rescue-init' not in old_entries
run_id = 'marble-readonly-rescue-' + uuid.uuid4().hex
entry = (HERE / 'readonly-rescue-init.sh').read_bytes()
watchdog = a.watchdog_module.read_bytes()
assert sha(watchdog) == WATCHDOG_SHA
additions = {'rescue-init': (entry, 0o755),
             'etc/marble-rescue-host-key': (a.host_key.read_bytes(), 0o600),
             'etc/marble-rescue-id': ((run_id + '\n').encode(), 0o444),
             'android/marble-initrd/modules/qcom-wdt.ko': (watchdog, 0o644)}
new_cpio = old_cpio[:trailer]
for n, (name, (data, mode)) in enumerate(additions.items()):
    new_cpio += newc_file(name, data, mode, 100000 + n)
new_cpio += old_cpio[trailer:]
roundtrip, _ = newc_entries(new_cpio)
assert set(roundtrip) - set(old_entries) == set(additions)
for name, value in old_entries.items():
    assert roundtrip[name] == value
for name, (data, mode) in additions.items():
    assert roundtrip[name][1] == data and roundtrip[name][0][1] & 0o777 == mode
ramdisk = gzip.compress(new_cpio, compresslevel=9, mtime=0)
tokens = original_tree['/chosen/bootargs'].rstrip(b'\0').decode('ascii').split()
drop = {'console=ttyMSM0,115200n8', 'pstore.compress=none', 'pstore.backend=ramoops',
        'systemd.show_status=0', 'rd.udev.log_level=3'}
assert drop <= set(tokens) and 'rdinit=/init' in tokens and 'panic=10' in tokens
tokens = [t for t in tokens if t not in drop]
tokens = ['rdinit=/rescue-init' if t == 'rdinit=/init' else 'panic=0' if t == 'panic=10' else t for t in tokens]
cmdline = ' '.join(tokens).encode('ascii')
assert 0 < len(cmdline) < 512 and tokens.count('rdinit=/rescue-init') == 1
a.output.mkdir()
dtb = a.output / 'rescue.dtb'
dtb.write_bytes(parts['fdt'])
subprocess.run([a.fdtput, '-t', 's', str(dtb), '/chosen', 'bootargs', cmdline.decode()], check=True)
new_tree = {k: bytes(v) for k, v in parse(dtb.read_bytes()).items()}
assert set(new_tree) == set(original_tree)
assert [k for k in new_tree if new_tree[k] != original_tree[k]] == ['/chosen/bootargs']
assert new_tree['/chosen/bootargs'] == cmdline + b'\0'
kernel, fdt = parts['kernel'], dtb.read_bytes()
header = bytearray(PAGE)
header[:8] = b'ANDROID!'
struct.pack_into('<10I', header, 8, len(kernel), 0x8000, len(ramdisk), 0x1000000,
                 0, 0xF00000, 0x100, PAGE, 2, 0)
header[48:48 + len(b'marble-ro-rescue')] = b'marble-ro-rescue'
header[64:64 + len(cmdline)] = cmdline
digest = hashlib.sha1()
for data in [kernel, ramdisk, b'', b'', fdt]:
    digest.update(data)
    digest.update(struct.pack('<I', len(data)))
header[576:596] = digest.digest()
struct.pack_into('<IQIIQ', header, 1632, 0, 0, 1660, len(fdt), 0)
image = bytes(header) + padded(kernel) + padded(ramdisk) + padded(fdt)
assert len(image) < 128 * 1024**2 and bytes(header[64:576]).split(b'\0', 1)[0] == cmdline
assert not any(header[608:1632])
offset = PAGE
for data in [kernel, ramdisk, fdt]:
    assert image[offset:offset + len(data)] == data
    offset += len(padded(data))
(a.output / 'readonly-rescue.img').write_bytes(image)
(a.output / 'rescue-initrd.cpio.gz').write_bytes(ramdisk)
report = dict(format='marble-readonly-rescue-android-v2-v1', run_id=run_id,
              original_fit_sha256=FIT_SHA, image_sha256=sha(image), image_bytes=len(image),
              cmdline=cmdline.decode(), cmdline_bytes=len(cmdline),
              kernel_unchanged=True, kernel_sha256=sha(kernel),
              dtb_changed_properties=['/chosen/bootargs'],
              original_initrd_entries_preserved=len(old_entries), added_initrd_entries=list(additions),
              initrd_sha256=sha(ramdisk), root_mount='ro,noload', pv_readonly=True,
              home_mounted=False, starts_installed_system=False, partition_writes=0,
              host_key_sha256=sha(a.host_key.read_bytes()))
report['watchdog_module_sha256'] = WATCHDOG_SHA
(a.output / 'readonly-rescue.json').write_text(json.dumps(report, indent=2) + '\n')
print(f'readonly_rescue_image=ready|bytes={len(image)}|sha256={sha(image)}|kernel=unchanged|root=ro,noload|partition_writes=0')
