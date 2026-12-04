#!/usr/bin/env python3
"""Replace only /init in the verified Marble std-v3 Android v4 image."""

import argparse
import gzip
import hashlib
import importlib.util
from pathlib import Path
import struct
import subprocess
import tempfile

BASELINE_SHA = "add31e5bd1c384621e2cf8fb8470f9cd739adf376ba2e3fe8e9b3ee240e243bc"
PARTITION_BYTES = 0x0C000000
OUTPUT_NAME = "boot-userdata-std-v4.img"
SOURCE = Path(__file__).resolve().parent

# Use the same Android header validation, kernel identity and LZ4 framing
# as the original packer without changing that rollback build's entry point.
spec = importlib.util.spec_from_file_location("marble_std_v3", SOURCE / "pack-marble-std-v3.py")
std_v3 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(std_v3)


def records(archive):
    offset = 0
    while archive[offset:offset + 6] == b"070701":
        header = archive[offset:offset + 110]
        size = int(header[54:62], 16)
        name_size = int(header[94:102], 16)
        name_end = offset + 110 + name_size
        name = archive[offset + 110:name_end - 1].removeprefix(b"./")
        start = std_v3.align(name_end, 4)
        end = std_v3.align(start + size, 4)
        if not name_size or archive[name_end - 1:name_end] != b"\0" or end > len(archive):
            raise ValueError("Invalid newc archive record")
        yield name, header, archive[start:start + size], offset, start, end
        if name == b"TRAILER!!!" and not any(archive[end:]):
            return
        offset = end
    raise ValueError("Invalid newc archive trailer")


def replace_init(archive, init):
    entries = list(records(archive))
    ((_, header, _, offset, start, end),) = [entry for entry in entries if entry[0] == b"init"]
    updated = (archive[:offset + 54] + f"{len(init):08x}".encode()
               + archive[offset + 62:start] + init.ljust(std_v3.align(len(init), 4), b"\0")
               + archive[end:entries[-1][-1]])
    updated = updated.ljust(std_v3.align(len(updated), 512), b"\0")
    expected = [(name, metadata, data) for name, metadata, data, *_ in entries]
    expected = [(name, header[:54] + f"{len(init):08x}".encode() + header[62:], init)
                if name == b"init" else (name, metadata, data)
                for name, metadata, data in expected]
    if [(name, metadata, data) for name, metadata, data, *_ in records(updated)] != expected:
        raise ValueError("Unexpected initramfs delta")
    return updated


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.name != OUTPUT_NAME or args.output.resolve() == args.baseline.resolve():
        parser.error(f"Output must be a separate file named {OUTPUT_NAME}")
    if args.output.is_symlink():
        parser.error("Output must not be a symlink")

    baseline = args.baseline.read_bytes()
    if hashlib.sha256(baseline).hexdigest() != BASELINE_SHA:
        raise ValueError("Verified std-v3 image checksum mismatch")
    kernel, ramdisk = std_v3.unpack(baseline)
    start = kernel.index(b"IKCFG_ST") + 8
    config = gzip.decompress(kernel[start:kernel.index(b"IKCFG_ED", start)])
    if hashlib.sha256(kernel).hexdigest() != std_v3.KERNEL_SHA or b"\nCONFIG_PID_NS=y\n" not in config:
        raise ValueError("Unexpected kernel or CONFIG_PID_NS setting")

    init = (SOURCE / "marble-userdata-init.sh").read_bytes()
    subprocess.run(["sh", "-n"], input=init, check=True)
    archive = replace_init(std_v3.lz4(ramdisk, "-d"), init)
    ramdisk = std_v3.lz4(archive, "-l", "-3")
    header = bytearray(baseline[:std_v3.PAGE])
    struct.pack_into("<II", header, 8, len(kernel), len(ramdisk))
    image = bytes(header) + kernel.ljust(std_v3.align(len(kernel)), b"\0")
    image += ramdisk.ljust(std_v3.align(len(ramdisk)), b"\0")
    if (len(image) > PARTITION_BYTES or std_v3.unpack(image) != (kernel, ramdisk)
            or std_v3.lz4(ramdisk, "-d") != archive):
        raise ValueError("Repacked image failed roundtrip or partition size check")

    with tempfile.NamedTemporaryFile(dir=args.output.parent, delete=False) as temp:
        temporary = Path(temp.name)
        try:
            temp.write(image)
            temp.close()
            temporary.chmod(0o644)
            temporary.replace(args.output)
        finally:
            temporary.unlink(missing_ok=True)
    print(f"{hashlib.sha256(image).hexdigest()}  {args.output.name}")


if __name__ == "__main__":
    main()
