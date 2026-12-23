#!/usr/bin/env python3
"""Recover vmlinux Module.symvers rows from a raw arm64 Image and its System.map."""

import argparse
import gzip
from pathlib import Path
import re
import struct
import sys
import zlib


def kernel_options(image):
    if image[56:60] != b"ARM\x64" or len(image) < 64:
        raise ValueError("expected a raw arm64 Image")
    flags, = struct.unpack_from("<Q", image, 24)
    if flags & 1:
        raise ValueError("big-endian Images are unsupported")
    marker = b"IKCFG_ST\x1f\x8b"
    start = image.index(marker) + len(b"IKCFG_ST")
    end = image.index(b"IKCFG_ED", start)
    config = gzip.decompress(image[start:end]).splitlines()
    required = {b"CONFIG_ARM64=y", b"CONFIG_MODVERSIONS=y", b"CONFIG_HAVE_ARCH_PREL32_RELOCATIONS=y"}
    if required - set(config) or b"CONFIG_MODULE_REL_CRCS=y" in config:
        raise ValueError("expected PREL32 symbols with absolute 32-bit module CRCs")


def load_map(path):
    symbols = {}
    for line in path.read_text().splitlines():
        row = line.split()
        if len(row) == 3:
            address, _, name = row
            symbols[name] = int(address, 16)
    return symbols


def read_string(image, address, identifier):
    if not 0 <= address < len(image):
        raise ValueError("export name or namespace points outside Image")
    end = image.index(b"\0", address, address + 512)
    value = image[address:end].decode("ascii")
    if not re.fullmatch(identifier, value):
        raise ValueError(f"invalid export name or namespace at offset {address:#x}")
    return value


def table_bounds(symbols, section, base, size):
    start = symbols[f"__start___{section}"] - base
    end = symbols[f"__stop___{section}"] - base
    if not 0 <= start <= end <= size or start % 4 or end % 4:
        raise ValueError(f"invalid {section} range in System.map")
    return start, end


def recover_rows(image, symbols):
    kernel_options(image)
    base = symbols["_text"]
    if symbols["_head"] != base:
        raise ValueError("Image start differs from _text in System.map")
    for suffix in ("_gpl_future", "_unused", "_unused_gpl"):
        for table in ("ksymtab", "kcrctab"):
            section = table + suffix
            if f"__start___{section}" in symbols:
                start, end = table_bounds(symbols, section, base, len(image))
                if start != end:
                    raise ValueError(f"unsupported nonempty {section}")

    rows = []
    names = set()
    for suffix, export_type in (("", "EXPORT_SYMBOL"), ("_gpl", "EXPORT_SYMBOL_GPL")):
        first, end = table_bounds(symbols, f"ksymtab{suffix}", base, len(image))
        crc_start, crc_end = table_bounds(symbols, f"kcrctab{suffix}", base, len(image))
        if (end - first) % 12 or end - first != 3 * (crc_end - crc_start):
            raise ValueError(f"export/CRC table size mismatch for {export_type}")
        for index, position in enumerate(range(first, end, 12)):
            name_at = position + 4 + struct.unpack_from("<i", image, position + 4)[0]
            namespace_at = position + 8 + struct.unpack_from("<i", image, position + 8)[0]
            name = read_string(image, name_at, r"[A-Za-z_][A-Za-z0-9_.$]*")
            namespace = read_string(image, namespace_at, r"[A-Za-z0-9_]*")
            if symbols.get(f"__ksymtab_{name}") != base + position or name in names:
                raise ValueError(f"Image and System.map disagree at export {name}")
            names.add(name)
            crc, = struct.unpack_from("<I", image, crc_start + index * 4)
            rows.append(f"0x{crc:08x}\t{name}\tvmlinux\t{export_type}\t{namespace}\n")
    if "module_layout" not in names:
        raise ValueError("no versioned module_layout export found")
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("system_map", type=Path)
    args = parser.parse_args()
    try:
        rows = recover_rows(args.image.read_bytes(), load_map(args.system_map))
    except (OSError, EOFError, ValueError, KeyError, zlib.error) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")
    sys.stdout.writelines(rows)


if __name__ == "__main__":
    main()
