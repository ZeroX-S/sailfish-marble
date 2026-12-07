#!/usr/bin/env python3
"""Build the Marble userdata v5 Android v4 boot image from pinned std-v3."""

import argparse
import hashlib
from pathlib import Path
import runpy
import struct
import subprocess
import sys
import tempfile

# Preserve the v3/v4 policies with explicit, canonical ordering:
# use Sailfish's legacy cgroups, panic on an oops, and reboot 3 s after a panic.
# No Android mtdoops fingerprint or CPU governor is inherited from the header.
CMDLINE = b"systemd.unified_cgroup_hierarchy=0 panic=3 oops=panic"
OUTPUT_NAME = "boot-userdata-std-v5.img"
STORAGE_OUTPUT_NAME = "boot-userdata-std-v6.img"
SOURCE = Path(__file__).resolve().parent


def publish(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as stream:
        stage = Path(stream.name)
        try:
            stream.write(data)
            stream.close()
            stage.chmod(0o644)
            stage.replace(path)
        finally:
            stage.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path, help="verified boot-cust-std-v3.img")
    parser.add_argument("output", type=Path)
    parser.add_argument("--storage-layout", action="store_true",
                        help="build v6 with the single-count Marble storage mount layout")
    args = parser.parse_args()
    manifest = args.output.with_suffix(".img.sha256")
    output_name = STORAGE_OUTPUT_NAME if args.storage_layout else OUTPUT_NAME
    if (args.output.name != output_name or args.output.is_symlink() or manifest.is_symlink()
            or args.baseline.resolve() in (args.output.resolve(), manifest.resolve())):
        parser.error(f"Choose a separate, non-symlink output named {output_name}")

    # Reuse the rollback packer's strict newc delta and Android header checks.
    sys.dont_write_bytecode = True
    v4 = runpy.run_path(str(SOURCE / "pack-marble-userdata-v4.py"))
    v3 = v4["std_v3"]
    baseline = args.baseline.read_bytes()
    if hashlib.sha256(baseline).hexdigest() != v4["BASELINE_SHA"]:
        raise ValueError("Verified std-v3 image checksum mismatch")
    kernel, baseline_ramdisk = v3.unpack(baseline)
    if hashlib.sha256(kernel).hexdigest() != v3.KERNEL_SHA:
        raise ValueError("Unexpected Marble kernel")

    init = (SOURCE / "marble-userdata-init.sh").read_bytes()
    if args.storage_layout:
        mount_root = b'bb mount -t ext4 -o rw,noatime "$device" /sysroot || rescue userdata-ext4-rw-mount-failed\n'
        if init.count(mount_root) != 1:
            raise ValueError("Unexpected userdata init root mount")
        layout = (SOURCE / "marble-userdata-storage.sh").read_bytes()
        init = init.replace(mount_root, layout)
        # With the bind mount in place, unwind child then parent on failure.
        slot_failure = b'    bb umount /sysroot || :\n    rescue userdata-slot-export-failed'
        if init.count(slot_failure) != 1:
            raise ValueError("Unexpected userdata init slot failure handling")
        init = init.replace(slot_failure, slot_failure.replace(b'umount /sysroot', b'umount /sysroot/home /sysroot'))
    subprocess.run(["sh", "-n"], input=init, check=True)
    archive = v4["replace_init"](v3.lz4(baseline_ramdisk, "-d"), init)
    ramdisk = v3.lz4(archive, "-l", "-3")

    header = bytearray(baseline[:v3.PAGE])
    struct.pack_into("<II", header, 8, len(kernel), len(ramdisk))
    header[44:1580] = CMDLINE.ljust(1536, b"\0")
    image = (bytes(header) + kernel.ljust(v3.align(len(kernel)), b"\0")
             + ramdisk.ljust(v3.align(len(ramdisk)), b"\0"))
    if (len(image) >= v4["PARTITION_BYTES"] or v3.unpack(image) != (kernel, ramdisk)
            or v3.lz4(ramdisk, "-d") != archive
            or image[44:1580].rstrip(b"\0") != CMDLINE):
        raise ValueError("Repacked image failed round-trip or 192 MiB limit check")

    digest_line = f"{hashlib.sha256(image).hexdigest()}  {args.output.name}\n"
    publish(args.output, image)
    publish(manifest, digest_line.encode("ascii"))
    print(digest_line, end="")


if __name__ == "__main__":
    main()
