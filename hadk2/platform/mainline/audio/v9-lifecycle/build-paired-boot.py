#!/usr/bin/env python3
"""Change only PID2032 DT resources and the embedded loader's FIT digest/size."""
import argparse
import gzip
import hashlib
import importlib.util
import json
import struct
import subprocess
from pathlib import Path
import zlib

HERE = Path(__file__).resolve().parent
MAINLINE = HERE.parents[1]
OLD_BOOT_SHA = '9d3b01385e0f9af6de92551d0678f7b8ade8f8a41e64366257eced468570703b'
OLD_FIT_SHA = '6b1400de5225bffa94c155e8cb16402439c452b254755cf77bfd4ae9cb3fc18d'
FIT_OFFSET = 0x100000
PAGE = 4096


def sha(data):
    return hashlib.sha256(data).hexdigest()


def load(path):
    spec = importlib.util.spec_from_file_location('marble_fit_properties', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


properties = load(MAINLINE / 'build-fit-ram-boot.py').fit_properties


def replace_properties(blob, changes):
    """Preserve node order, strings, reserve map and tokens; replace named values."""
    header = list(struct.unpack_from('>10I', blob))
    assert header[0] == 0xd00dfeed and header[1] == len(blob)
    cursor = header[2]
    strings = blob[header[3]:header[3] + header[8]]
    stack, tokens, used = [], bytearray(), set()
    while True:
        begin = cursor
        token, = struct.unpack_from('>I', blob, cursor)
        cursor += 4
        if token == 1:
            end = blob.index(0, cursor)
            stack.append(blob[cursor:end].decode())
            cursor = (end + 4) & ~3
            tokens += blob[begin:cursor]
        elif token == 2:
            stack.pop()
            tokens += struct.pack('>I', token)
        elif token == 3:
            size, name_offset = struct.unpack_from('>II', blob, cursor)
            cursor += 8
            name = strings[name_offset:strings.index(0, name_offset)].decode()
            key = '/'.join([*stack, name])
            value = blob[cursor:cursor + size]
            cursor = (cursor + size + 3) & ~3
            if key in changes:
                value = changes[key]
                used.add(key)
            tokens += struct.pack('>III', 3, len(value), name_offset)
            tokens += value + bytes((-len(value)) % 4)
        elif token == 4:
            tokens += struct.pack('>I', token)
        elif token == 9:
            tokens += struct.pack('>I', token)
            break
        else:
            raise ValueError('unexpected FDT token')
    assert used == set(changes) and not stack
    prefix = blob[40:header[2]]
    header[3] = 40 + len(prefix) + len(tokens)
    header[9] = len(tokens)
    header[1] = header[3] + len(strings)
    output = struct.pack('>10I', *header) + prefix + tokens + strings
    before, after = properties(blob), properties(output)
    assert before.keys() == after.keys()
    assert {key for key in before if bytes(before[key]) != bytes(after[key])} == set(changes)
    assert all(bytes(after[key]) == value for key, value in changes.items())
    return output


def dt_resources(dtb, output):
    tree = {key: bytes(value) for key, value in properties(dtb).items()}
    top = '/soc@0/geniqup@8c0000/i2c@880000/audio-codec@34'
    bottom = top[:-2] + '35'
    controller = '/soc@0/pinctrl@f100000'
    for node, address in [(top, 0x34), (bottom, 0x35)]:
        assert tree[node + '/compatible'] == b'awinic,aw88261\0'
        assert tree[node + '/reg'] == struct.pack('>I', address)
        assert not any(node + '/' + key in tree for key in ['reset-gpios', 'irq-gpios'])
    tlmm, = struct.unpack('>I', tree[controller + '/phandle'])
    assert tree['/sound/spksw-gpios'] == struct.pack('>3I', tlmm, 52, 0)
    maximum = max(struct.unpack('>I', value)[0] for key, value in tree.items() if key.endswith('/phandle'))
    path = output / 'paired-audio.dtb'
    path.write_bytes(dtb)

    def node(name):
        subprocess.run(['fdtput', '-c', str(path), name], check=True)

    def put(name, key, kind, *values):
        subprocess.run(['fdtput', '-t', kind, str(path), name, key, *map(str, values)], check=True)

    removed = []
    for name, gpio in [('speaker-top-reset-hog', 1), ('speaker-bottom-reset-hog', 120)]:
        old = controller + '/' + name
        assert tree[old + '/gpios'] == struct.pack('>2I', gpio, 0)
        assert tree[old + '/output-high'] == b'' and tree[old + '/gpio-hog'] == b''
        subprocess.run(['fdtput', '-r', str(path), old], check=True)
        removed.append(old)
    added_states = []
    for channel, amp, reset, irq in [('top', top, 1, 88), ('bottom', bottom, 120, 63)]:
        handles = []
        for state, high in [('default', True), ('sleep', False)]:
            state_node = controller + '/aw-v9-' + channel + '-' + state
            node(state_node)
            maximum += 1
            put(state_node, 'phandle', 'x', f'{maximum:x}')
            handles.append(maximum)
            pin = state_node + '/reset-pins'
            node(pin)
            put(pin, 'pins', 's', 'gpio' + str(reset))
            put(pin, 'function', 's', 'gpio')
            put(pin, 'drive-strength', 'u', 2)
            put(pin, 'bias-pull-down', 'bx')
            put(pin, 'output-high' if high else 'output-low', 'bx')
            # V9's top default pinctrl explicitly configures IRQ88. The bottom
            # default state contains reset120 only; its IRQ is an input request.
            if channel == 'top' and state == 'default':
                pin = state_node + '/irq-pins'
                node(pin)
                put(pin, 'pins', 's', 'gpio88')
                put(pin, 'function', 's', 'gpio')
                put(pin, 'drive-strength', 'u', 2)
                put(pin, 'bias-disable', 'bx')
                put(pin, 'input-enable', 'bx')
            added_states.append(state_node)
        put(amp, 'reset-gpios', 'x', f'{tlmm:x}', f'{reset:x}', 0)
        put(amp, 'irq-gpios', 'x', f'{tlmm:x}', f'{irq:x}', 0)
        put(amp, 'pinctrl-names', 's', 'default', 'sleep')
        put(amp, 'pinctrl-0', 'x', f'{handles[0]:x}')
        put(amp, 'pinctrl-1', 'x', f'{handles[1]:x}')
        put(amp, 'awinic,v9-resources', 'bx')
    after = {key: bytes(value) for key, value in properties(path.read_bytes()).items()}
    allowed_amp = {node + '/' + key for node in [top, bottom] for key in
                   ['reset-gpios', 'irq-gpios', 'pinctrl-names', 'pinctrl-0', 'pinctrl-1', 'awinic,v9-resources']}
    differences = {key for key in tree.keys() | after.keys() if tree.get(key) != after.get(key)}
    assert all(key in allowed_amp or any(key.startswith(prefix + '/') for prefix in removed + added_states)
               for key in differences), sorted(differences)
    assert not any(key in tree for key in allowed_amp)
    assert all(key not in after for key in tree if any(key.startswith(old + '/') for old in removed))
    for node_name, reset, irq in [(top, 1, 88), (bottom, 120, 63)]:
        assert after[node_name + '/reset-gpios'] == struct.pack('>3I', tlmm, reset, 0)
        assert after[node_name + '/irq-gpios'] == struct.pack('>3I', tlmm, irq, 0)
        assert after[node_name + '/pinctrl-names'] == b'default\0sleep\0'
        assert after[node_name + '/awinic,v9-resources'] == b''
    return path.read_bytes(), sorted(differences)


def build(baseline, output):
    old = baseline.read_bytes()
    if sha(old) != OLD_BOOT_SHA:
        raise ValueError('baseline boot image does not match the accepted exact image')
    if output.exists():
        raise ValueError('output must be new')
    header = old[:PAGE]
    kernel_size, ramdisk, _, header_size = struct.unpack_from('<4I', header, 8)
    assert old[:8] == b'ANDROID!' and header_size == 1584 and ramdisk == 0
    assert struct.unpack_from('<I', header, 40)[0] == 4 and struct.unpack_from('<I', header, 1580)[0] == 0
    decoder = zlib.decompressobj(31)
    binary = decoder.decompress(old[PAGE:PAGE + kernel_size])
    assert decoder.eof
    loader_dtb = decoder.unused_data
    assert loader_dtb[:4] == b'\xd0\x0d\xfe\xed' and len(loader_dtb) == struct.unpack_from('>I', loader_dtb, 4)[0]
    fit_size = struct.unpack_from('>I', old, FIT_OFFSET + 4)[0]
    old_fit = old[FIT_OFFSET:FIT_OFFSET + fit_size]
    assert sha(old_fit) == OLD_FIT_SHA
    before = {key: bytes(value) for key, value in properties(old_fit).items()}
    for name in ['kernel', 'ramdisk', 'fdt']:
        assert sha(before['/images/' + name + '/data']) == before['/images/' + name + '/hash-1/value'].hex()
    output.mkdir(parents=True)
    dtb, dt_delta = dt_resources(before['/images/fdt/data'], output)
    new_fit = replace_properties(old_fit, {'/images/fdt/data': dtb,
                                         '/images/fdt/hash-1/value': hashlib.sha256(dtb).digest()})
    new_fit_sha = sha(new_fit)
    old_blocks, new_blocks = (len(old_fit) + PAGE - 1) // PAGE, (len(new_fit) + PAGE - 1) // PAGE
    # Keep the exact compiled UFS read geometry and partition extent guards.
    assert old_blocks == new_blocks
    replacements = {
        f'fit_bytes={len(old_fit):x}'.encode() + b'\0': f'fit_bytes={len(new_fit):x}'.encode() + b'\0',
        b'expected_fit_sha=' + OLD_FIT_SHA.encode() + b'\0': b'expected_fit_sha=' + new_fit_sha.encode() + b'\0',
    }
    updated = binary
    offsets = []
    for old_string, new_string in replacements.items():
        assert len(old_string) == len(new_string) and binary.count(old_string) == 1
        offset = binary.index(old_string)
        offsets.append((offset, offset + len(old_string)))
        updated = updated.replace(old_string, new_string)
    assert len(updated) == len(binary)
    assert all(a == b or any(lo <= index < hi for lo, hi in offsets)
               for index, (a, b) in enumerate(zip(binary, updated)))
    assert b'fit_blocks=' + f'{new_blocks:x}'.encode() + b'\0' in updated
    payload = gzip.compress(updated, compresslevel=9, mtime=0) + loader_dtb
    new_header = bytearray(header)
    struct.pack_into('<I', new_header, 8, len(payload))
    stage = bytes(new_header) + payload
    stage += bytes((-len(stage)) % PAGE)
    assert len(stage) < FIT_OFFSET
    image = stage.ljust(FIT_OFFSET, b'\0') + new_fit.ljust(new_blocks * PAGE, b'\0')
    assert len(image) == len(old)
    verify = zlib.decompressobj(31)
    assert verify.decompress(image[PAGE:PAGE + len(payload)]) == updated
    assert verify.unused_data == loader_dtb
    assert image[FIT_OFFSET:FIT_OFFSET + len(new_fit)] == new_fit
    assert header[:8] == new_header[:8] and header[12:] == new_header[12:]
    (output / 'paired-audio-fit.itb').write_bytes(new_fit)
    (output / 'boot-audio-v9.img').write_bytes(image)
    (output / 'loader-env-changes.json').write_text(json.dumps(
        [{'before': key.rstrip(b'\0').decode(), 'after': value.rstrip(b'\0').decode()}
         for key, value in replacements.items()], indent=2) + '\n')
    result = {'baseline_boot_sha256': OLD_BOOT_SHA, 'baseline_FIT_sha256': OLD_FIT_SHA,
              'new_boot_sha256': sha(image), 'new_boot_bytes': len(image), 'new_FIT_sha256': new_fit_sha,
              'old_FIT_bytes': len(old_fit), 'new_FIT_bytes': len(new_fit), 'UFS_read_blocks_unchanged': new_blocks,
              'loader_changes': 'only same-length default-environment FIT byte count and digest strings',
              'loader_board_DTB': 'byte-identical', 'loader_code_outside_env_ranges': 'byte-identical',
              'kernel_and_initrd': 'byte-identical', 'boot_header_except_compressed_payload_size': 'byte-identical',
              'FIT_changed_properties': ['/images/fdt/data', '/images/fdt/hash-1/value'],
              'DT_changed_properties': dt_delta, 'hardware_tests': 'not-run'}
    (output / 'boot-review.json').write_text(json.dumps(result, indent=2) + '\n')
    print('paired_V9_boot=ready|kernel_initrd_loader_code=unchanged|UFS_geometry=unchanged|GPIO_handoff=prepared|phone_writes=0')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('baseline', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    build(args.baseline, args.output)
