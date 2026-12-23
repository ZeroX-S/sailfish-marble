#!/usr/bin/env python3
"""Build a bounded Android v2 RAM trial from the verified official LVM2 FIT.

Only the two Wave 11 memory reservations may differ from the installed FIT.
The command line fits in the first 512-byte field, including its terminator.
"""

import argparse
import hashlib
import json
from pathlib import Path
import struct

from repack_marble_fit import HERE, load


PAGE = 4096
FIT_OFFSET = 0x100000
REMOVED = {
    "/reserved-memory/memory@bb000000/reg": struct.pack(">4I", 0, 0xBB000000, 0, 0x05000000),
    "/reserved-memory/memory@bb000000/no-map": b"",
    "/reserved-memory/memory@c0000000/reg": struct.pack(">4I", 0, 0xC0000000, 0, 0x20000000),
    "/reserved-memory/memory@c0000000/no-map": b"",
}
DROP = {"console=ttyMSM0,115200n8", "pstore.compress=none", "pstore.backend=ramoops"}
REQUIRED = {
    "rdinit=/init", "rootfstype=ramfs", "quiet", "loglevel=3",
    "vt.global_cursor_default=0", "systemd.show_status=0", "rd.udev.log_level=3",
    "msm.skip_gpu=1", "msm.separate_gpu_kms=1", "msm.marble_sde_compat=1",
    "androidboot.baseband=msm", "systemd.unified_cgroup_hierarchy=1",
}


def sha(blob):
    return hashlib.sha256(blob).hexdigest()


def checked(path, expected):
    data = path.read_bytes()
    if sha(data) != expected:
        raise ValueError(f"input SHA-256 differs: {path}")
    return data


def padded(blob):
    return blob + bytes((-len(blob)) % PAGE)


def build(args):
    parser = load(HERE / "build-fit-ram-boot.py").fit_properties
    baseline = checked(args.baseline, args.baseline_sha256)
    if baseline[:8] != b"ANDROID!" or struct.unpack_from("<I", baseline, 40)[0] != 4:
        raise ValueError("expected the official Android v4 U-Boot plus FIT image")
    fit_bytes = struct.unpack_from(">I", baseline, FIT_OFFSET + 4)[0]
    old_fit = parser(baseline[FIT_OFFSET:FIT_OFFSET + fit_bytes])
    candidate_fit = checked(args.fit, args.fit_sha256)
    fit = parser(candidate_fit)
    parts = {}
    for name in ("kernel", "ramdisk", "fdt"):
        prefix = f"/images/{name}/"
        data = bytes(fit[prefix + "data"])
        if bytes(fit[prefix + "hash-1/value"]) != hashlib.sha256(data).digest():
            raise ValueError(f"candidate FIT {name} hash differs")
        if bytes(old_fit[prefix + "hash-1/value"]) != hashlib.sha256(old_fit[prefix + "data"]).digest():
            raise ValueError(f"baseline FIT {name} hash differs")
        if name != "fdt" and data != bytes(old_fit[prefix + "data"]):
            raise ValueError(f"RAM trial must retain the installed {name}")
        parts[name] = data
    old_tree = {key: bytes(value) for key, value in parser(bytes(old_fit['/images/fdt/data'])).items()}
    tree = {key: bytes(value) for key, value in parser(parts['fdt']).items()}
    if {key: value for key, value in old_tree.items() if key not in tree} != REMOVED:
        raise ValueError("the DTB deletions differ from the two reviewed reservations")
    if {key: value for key, value in old_tree.items() if key not in REMOVED} != tree:
        raise ValueError("candidate DTB changes another property")
    full = tree['/chosen/bootargs'].rstrip(b'\0').decode('ascii').split()
    if not DROP <= set(full) or not REQUIRED <= set(full):
        raise ValueError("the candidate command line lacks a reviewed argument")
    cmdline = ' '.join(token for token in full if token not in DROP).encode('ascii')
    if not 0 < len(cmdline) < 512:
        raise ValueError("RAM trial command line must fit before byte 576, without truncation")

    kernel, ramdisk, dtb = (parts[name] for name in ('kernel', 'ramdisk', 'fdt'))
    header = bytearray(PAGE)
    header[:8] = b'ANDROID!'
    struct.pack_into('<10I', header, 8, len(kernel), 0x8000, len(ramdisk), 0x1000000,
                     0, 0xF00000, 0x100, PAGE, 2, 0)
    header[48:48 + len(b'marble-ramtrial')] = b'marble-ramtrial'
    header[64:64 + len(cmdline)] = cmdline
    digest = hashlib.sha1()
    for data in (kernel, ramdisk, b'', b'', dtb):
        digest.update(data)
        digest.update(struct.pack('<I', len(data)))
    header[576:596] = digest.digest()
    struct.pack_into('<IQIIQ', header, 1632, 0, 0, 1660, len(dtb), 0)
    image = bytes(header) + padded(kernel) + padded(ramdisk) + padded(dtb)
    if len(image) > 128 * 1024**2:
        raise ValueError("RAM trial exceeds the reviewed transfer bound")
    if bytes(header[64:576]).split(b'\0', 1)[0] != cmdline or any(header[608:1632]):
        raise ValueError("the Android v2 header does not retain the full reviewed command line")
    offset = PAGE
    for data in (kernel, ramdisk, dtb):
        if image[offset:offset + len(data)] != data:
            raise ValueError("RAM image payload differs from the checked FIT")
        offset += len(padded(data))
    report = {
        'format': 'marble-android-v2-memory-ram-trial-v1',
        'baseline_sha256': sha(baseline), 'fit_sha256': sha(candidate_fit),
        'image_sha256': sha(image), 'image_bytes': len(image),
        'cmdline_bytes': len(cmdline), 'cmdline': cmdline.decode(),
        'removed_arguments': sorted(DROP), 'removed_dtb_properties': sorted(REMOVED),
        'payload_sha256': {name: sha(data) for name, data in parts.items()},
    }
    with args.output.open('xb') as stream:
        stream.write(image)
    with args.output.with_suffix('.json').open('x') as stream:
        json.dump(report, stream, indent=2)
        stream.write('\n')
    print(f"marble_memory_ram_trial=ready|header=android-v2|cmdline_bytes={len(cmdline)}|"
          f"bytes={len(image)}|sha256={sha(image)}|boot-partition-writes=none")


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('baseline', type=Path)
    cli.add_argument('fit', type=Path)
    cli.add_argument('output', type=Path)
    cli.add_argument('--baseline-sha256', required=True)
    cli.add_argument('--fit-sha256', required=True)
    build(cli.parse_args())
