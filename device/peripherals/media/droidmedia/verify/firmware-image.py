#!/usr/bin/env python3
"""Inspect the Qualcomm ELF32 firmware container without staging any firmware."""

import argparse
import hashlib
from pathlib import Path
import struct


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    args = parser.parse_args()
    image = args.image.read_bytes()
    if len(image) < 52 or image[:6] != b"\x7fELF\x01\x01":
        raise SystemExit("expected a little-endian ELF32 firmware container")
    phoff, = struct.unpack_from("<I", image, 28)
    entry_size, count = struct.unpack_from("<HH", image, 42)
    if entry_size != 32 or phoff != 52 or not count or phoff + count * entry_size > len(image):
        raise SystemExit("invalid program header table")
    split = False
    for index in range(count):
        typ, offset, _, physical, filesz, memsz, flags, _ = struct.unpack_from(
            "<8I", image, phoff + index * entry_size
        )
        outside = offset + filesz > len(image)
        split |= outside
        print(f"segment={index:02}|type={typ}|flags={flags:#010x}|physical={physical:#010x}"
              f"|offset={offset:#010x}|filesz={filesz}|memsz={memsz}|inline={int(not outside)}")
    print(f"firmware={args.image.name}|bytes={len(image)}|phnum={count}|split={int(split)}"
          f"|sha256={hashlib.sha256(image).hexdigest()}")


if __name__ == "__main__":
    main()
