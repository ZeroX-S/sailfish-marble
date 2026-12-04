#!/usr/bin/env python3
"""Repack the verified Marble PID-namespace boot image for stock systemd."""

import argparse
import gzip
import hashlib
from pathlib import Path
import struct
import subprocess
import tempfile

PAGE = 4096
ROLLBACK_SHA = "2ad053347ce2a2f3e464bc26569161e27329257051b36b6757daa5431d1207e0"
KERNEL_SHA = "da49d71e67f5545b70c68d5c4078e7ce674daed33c288e61209fa7f171643d67"
CMDLINE = b"panic=3 oops=panic systemd.unified_cgroup_hierarchy=0"


def align(length, boundary=PAGE):
    return (length + boundary - 1) // boundary * boundary


def unpack(image):
    if (image[:8] != b"ANDROID!" or struct.unpack_from("<I", image, 20)[0] != 1584
            or struct.unpack_from("<I", image, 40)[0] != 4
            or struct.unpack_from("<I", image, 1580)[0] != 0):
        raise ValueError("Expected an unsigned Android v4 boot image")
    kernel_size, ramdisk_size = struct.unpack_from("<II", image, 8)
    start = PAGE + align(kernel_size)
    if len(image) != start + align(ramdisk_size):
        raise ValueError("Inconsistent image size")
    return image[PAGE:PAGE + kernel_size], image[start:start + ramdisk_size]


def lz4(data, *args):
    return subprocess.run(["lz4", *args, "-c"], input=data, check=True,
                          stdout=subprocess.PIPE).stdout


def patch_initramfs(archive):
    offset = 0
    while offset + 110 <= len(archive):
        header = archive[offset:offset + 110]
        if header[:6] != b"070701":
            break
        size = int(header[54:62], 16)
        name_size = int(header[94:102], 16)
        start = align(offset + 110 + name_size, 4)
        end = align(start + size, 4)
        name = archive[offset + 110:offset + 109 + name_size]
        if name in (b"init", b"./init"):
            init = archive[start:start + size]
            listener = b"if start_usb; then start_ssh || :; fi\n"
            if init.count(listener) != 2 or b'[ "$device" = /dev/sda31 ]' not in init:
                raise ValueError("Unexpected persistent initramfs")
            init = init.replace(listener, b"")
            validate = b'validate_root || { bb umount /sysroot; rescue cust-root-invalid; }\n'
            adaptation = b"""if [ ! -x /sysroot/usr/local/libexec/marble-usb-ecm-setup ] ||
   [ ! -f /sysroot/etc/systemd/system/sysinit.target.wants/marble-usb-ecm.service ]; then
    bb umount /sysroot
    rescue cust-standard-adaptation-missing
fi
"""
            if init.count(validate) != 1:
                raise ValueError("Unexpected read-only root validation")
            init = init.replace(validate, validate + adaptation)
            # Rescue still owns its initramfs gadget on a failed root handoff.
            # For normal boot, seed the trusted public key only on a fresh root.
            handoff = b"handoff cust\n"
            seed = b"""if [ -e /run/marble-hardware ] && [ -s /root/.ssh/authorized_keys ] &&
   [ ! -s /sysroot/root/.ssh/authorized_keys ] && [ ! -L /sysroot/root/.ssh/authorized_keys ]; then
    bb mkdir -m 0700 -p /sysroot/root/.ssh &&
        bb cp -p /root/.ssh/authorized_keys /sysroot/root/.ssh/authorized_keys ||
        rescue cust-recovery-key-failed
fi
"""
            if init.count(handoff) != 1:
                raise ValueError("Unexpected persistent root handoff")
            init = init.replace(handoff, seed + handoff)
            prefix = archive[:offset + 54] + f"{len(init):08x}".encode() + archive[offset + 62:start]
            updated = prefix + init.ljust(align(len(init), 4), b"\0") + archive[end:]
            return updated.ljust(align(len(updated), 512), b"\0")
        offset = end
    raise ValueError("Missing init in verified ramdisk")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rollback_v2", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.resolve() == args.rollback_v2.resolve() or args.output.name != "boot-cust-std-v3.img":
        parser.error("Output must be named boot-cust-std-v3.img")
    baseline = args.rollback_v2.read_bytes()
    if hashlib.sha256(baseline).hexdigest() != ROLLBACK_SHA:
        raise ValueError("Rollback image checksum mismatch")
    kernel, ramdisk = unpack(baseline)
    start = kernel.index(b"IKCFG_ST") + 8
    config = gzip.decompress(kernel[start:kernel.index(b"IKCFG_ED", start)])
    if hashlib.sha256(kernel).hexdigest() != KERNEL_SHA or b"\nCONFIG_PID_NS=y\n" not in config:
        raise ValueError("Unexpected kernel or CONFIG_PID_NS setting")

    archive = patch_initramfs(lz4(ramdisk, "-d"))
    ramdisk = lz4(archive, "-l", "-3")
    header = bytearray(baseline[:PAGE])
    struct.pack_into("<II", header, 8, len(kernel), len(ramdisk))
    header[44:1580] = CMDLINE.ljust(1536, b"\0")
    image = bytes(header) + kernel.ljust(align(len(kernel)), b"\0")
    image += ramdisk.ljust(align(len(ramdisk)), b"\0")
    if len(image) > 0x0C000000 or unpack(image) != (kernel, ramdisk) or lz4(ramdisk, "-d") != archive:
        raise ValueError("Repacked boot image verification failed")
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
