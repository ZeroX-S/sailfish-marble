#!/usr/bin/env python3
"""Add a Marble framebuffer witness before the unmodified ARM64 entry target."""

import argparse
import hashlib
from pathlib import Path
import struct


BRANCH = 0x14000000
BRANCH_MASK = 0xFC000000
RESUME = struct.pack("<I", 0xD421B740)


def encode_branch(origin, target):
    delta = target - origin
    if delta % 4 or not -(1 << 27) <= delta < (1 << 27):
        raise ValueError("ARM64 branch target is outside the 26-bit displacement")
    return BRANCH | ((delta // 4) & 0x03FFFFFF)


def mark_image(original, stub):
    if original[56:60] != b"ARMd" or len(original) < 64:
        raise ValueError("Expected a raw ARM64 Image")
    text_offset, span, flags = struct.unpack_from("<QQQ", original, 8)
    if text_offset or not flags & 8 or flags & 1 or not len(original) <= span < (128 << 20):
        raise ValueError("Expected a relocatable, little-endian ARM64 Image")

    # EFI Images first execute an MZ signature instruction, then branch.
    offset = 4 if original.startswith(b"MZ") else 0
    word, = struct.unpack_from("<I", original, offset)
    if word & BRANCH_MASK != BRANCH:
        raise ValueError("Expected a direct branch to the original ARM64 entry")
    immediate = word & 0x03FFFFFF
    primary = offset + (immediate if immediate < 1 << 25 else immediate - (1 << 26)) * 4
    if not 64 <= primary < len(original):
        raise ValueError("Original ARM64 entry is outside the file")
    if len(stub) % 4 or not stub.endswith(RESUME) or stub.count(RESUME) != 1:
        raise ValueError("Expected a word-aligned marker ending with its resume trap")

    start = (span + 4095) & ~4095
    image = bytearray(original)
    struct.pack_into("<I", image, offset, encode_branch(offset, start))
    struct.pack_into("<Q", image, 16, start + len(stub))
    image.extend(bytes(start - len(image)))
    image.extend(stub[:-4])
    image.extend(struct.pack("<I", encode_branch(len(image), primary)))
    return image, primary, start


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("marker_binary", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        data, primary, marker = mark_image(args.image.read_bytes(), args.marker_binary.read_bytes())
        with args.output.open("xb") as stream:
            stream.write(data)
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(f"marble_linux_entry_marker=packed|primary={primary:#x}|marker={marker:#x}|"
          f"sha256={hashlib.sha256(data).hexdigest()}")


if __name__ == "__main__":
    main()
