#!/usr/bin/env python3
"""Pack an offline-only ARM64 FDT handoff candidate for Android boot v4."""

import argparse
import hashlib
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
LIBFDT_SOURCES = (
    "fdt.c", "fdt_ro.c", "fdt_rw.c", "fdt_wip.c", "fdt_sw.c",
    "fdt_empty_tree.c", "fdt_addresses.c", "fdt_strerror.c",
)


def execute(args, cwd=None):
    subprocess.run([str(item) for item in args], cwd=cwd, check=True)


def branch_offset(pc, instruction):
    immediate = instruction & 0x3FFFFFF
    if immediate & 0x2000000:
        immediate -= 0x4000000
    return pc + immediate * 4


def image_metadata(kernel):
    if len(kernel) < 64 or kernel[56:60] != b"ARMd":
        raise ValueError("Expected a raw ARM64 Image")
    text_offset, size, flags = struct.unpack_from("<QQQ", kernel, 8)
    if text_offset or not flags & 8 or flags & 1 or size < len(kernel) or size % 8:
        raise ValueError("Image must allow little-endian relocated boot at a 2-MiB boundary")
    for offset in (0, 4):
        instruction = struct.unpack_from("<I", kernel, offset)[0]
        if instruction & 0xFC000000 == 0x14000000:
            entry = branch_offset(offset, instruction)
            if 64 <= entry < len(kernel):
                return size, offset, instruction
    raise ValueError("Image header has no supported primary-entry branch")


def build_shim(args, scratch):
    board = scratch / "board.dtb"
    shutil.copyfile(args.dtb, board)
    execute([args.fdtput, "-t", "s", board, "/chosen", "bootargs", args.bootargs])
    libfdt = args.linux_source / "scripts/dtc/libfdt"
    sources = [HERE / "fastboot-shim.S", HERE / "fastboot-shim.c", *(libfdt / f for f in LIBFDT_SOURCES)]
    objects = []
    for source in sources:
        obj = scratch / f"{source.name}.o"
        execute([args.clang, "--target=aarch64-linux-gnu", "-I", libfdt, "-O2",
                 "-ffreestanding", "-fno-stack-protector", "-fno-builtin", "-fPIC",
                 "-fvisibility=hidden", "-fdata-sections", "-ffunction-sections",
                 "-fno-unwind-tables", "-fno-asynchronous-unwind-tables",
                 "-mgeneral-regs-only", "-mstrict-align", "-c", source, "-o", obj], cwd=scratch)
        objects.append(obj)
    elf = scratch / "shim.elf"
    binary = scratch / "shim.bin"
    execute([args.linker, "-T", HERE / "fastboot-shim.ld", "--gc-sections", "--no-undefined",
             "--build-id=none", "-o", elf, *objects])
    symbols = {}
    listing = subprocess.check_output([args.nm, "-n", str(elf)], text=True)
    for line in listing.splitlines():
        fields = line.split()
        if len(fields) == 3:
            symbols[fields[2]] = int(fields[0], 16)
    execute([args.objcopy, "-O", "binary", elf, binary])
    if symbols["fastboot_shim_start"] != 0:
        raise ValueError("Fastboot shim is not linked at offset zero")
    return bytearray(binary.read_bytes()), symbols


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("dtb", type=Path)
    parser.add_argument("linux_source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--bootargs", required=True)
    parser.add_argument("--clang", default="clang")
    parser.add_argument("--linker", default="ld.lld")
    parser.add_argument("--objcopy", default="llvm-objcopy")
    parser.add_argument("--nm", default="llvm-nm")
    parser.add_argument("--fdtput", default="fdtput")
    args = parser.parse_args()
    args.linux_source = args.linux_source.resolve()
    if args.output.exists():
        parser.error("Output already exists")
    image = bytearray(args.image.read_bytes())
    image_size, branch, instruction = image_metadata(image)
    prefix = (image_size + 4095) & ~4095
    distance = prefix - branch
    if distance & 3 or distance >= (128 << 20):
        raise ValueError("Staged Image cannot be reached by the header branch")
    with tempfile.TemporaryDirectory(prefix="fastboot-shim-") as tmp:
        shim, symbols = build_shim(args, Path(tmp))
    size = symbols["fastboot_shim_end"]
    if size < len(shim) or size > 4 << 20:
        raise ValueError("Unexpected shim span")
    parameter_offset = symbols["shim_parameters"]
    if struct.unpack_from("<Q", shim, parameter_offset)[0] != 0x6D6172626C657368:
        raise ValueError("Shim parameter marker is missing")

    struct.pack_into("<QQQQQ", shim, parameter_offset, prefix, len(image), image_size, branch, instruction)
    struct.pack_into("<I", image, branch, 0x14000000 | (distance >> 2))
    struct.pack_into("<Q", image, 16, prefix + size)
    image.extend(bytes(prefix - len(image)))
    image.extend(shim)
    image.extend(bytes(size - len(shim)))
    with args.output.open("xb") as file:
        file.write(image)
    digest = hashlib.sha256(image).hexdigest()
    print(f"marble_fastboot_shim=packed|source_image_bytes={prefix}|shim_bytes={size}|sha256={digest}")


if __name__ == "__main__":
    main()
