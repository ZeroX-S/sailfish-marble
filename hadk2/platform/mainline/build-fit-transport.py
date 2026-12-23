#!/usr/bin/env python3
"""Wrap a verified FIT for Marble's Android v4 Fastboot transport."""

import argparse
import hashlib
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


PAGE = 4096
FASTBOOT_BUFFER = 0x7000000
FIT_MAGIC = 0xD00DFEED


def image_size(fit):
    return PAGE + ((len(fit) + PAGE - 1) & -PAGE)


def verify_transport(path, fit, size):
    image = path.read_bytes()
    if len(image) != size or image[:8] != b"ANDROID!":
        raise ValueError("invalid Android v4 transport size or magic")
    kernel, ramdisk, os_version, header = struct.unpack_from("<4I", image, 8)
    version, = struct.unpack_from("<I", image, 40)
    signature, = struct.unpack_from("<I", image, 1580)
    if (kernel, ramdisk, os_version, header, version, signature) != (len(fit), 0, 0, 1584, 4, 0):
        raise ValueError("unexpected field in the transport header")
    if (any(image[24:40]) or any(image[44:PAGE]) or image[PAGE:PAGE + kernel] != fit or
            any(image[PAGE + kernel:])):
        raise ValueError("transport contents differ from the input FIT or contain unexpected data")
    return hashlib.sha256(image).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fit", type=Path, help="verified U-Boot FIT")
    parser.add_argument("mkbootimg", type=Path, help="AOSP mkbootimg.py")
    parser.add_argument("output", type=Path, help="new output directory")
    parser.add_argument("--pad-to", type=lambda value: int(value, 0),
                        help="exact page-aligned size expected by the U-Boot Fastboot guard")
    args = parser.parse_args()
    if args.output.exists() or args.output.is_symlink():
        parser.error("output directory already exists")
    fit = args.fit.read_bytes()
    if len(fit) < 40 or struct.unpack_from(">II", fit) != (FIT_MAGIC, len(fit)):
        parser.error("expected a complete FIT without trailing data")
    natural_size = image_size(fit)
    size = natural_size if args.pad_to is None else args.pad_to
    if size < natural_size:
        parser.error(f"natural v4 size {natural_size:#x} exceeds the requested guard size {size:#x}")
    if size > FASTBOOT_BUFFER or size % PAGE:
        parser.error("transport size must be page-aligned and within the U-Boot Fastboot buffer")

    with tempfile.TemporaryDirectory(prefix=".marble-fit-v4-", dir=args.output.parent) as temporary:
        bundle = Path(temporary) / "bundle"
        bundle.mkdir()
        boot = bundle / "stage2-fit-transport-v4.img"
        subprocess.run([sys.executable, args.mkbootimg, "--header_version", "4", "--pagesize", str(PAGE),
                        "--kernel", args.fit, "-o", boot], check=True)
        if boot.stat().st_size != natural_size:
            raise ValueError("AOSP mkbootimg produced an unexpected natural transport size")
        with boot.open("r+b") as stream:
            stream.truncate(size)
        checksum = verify_transport(boot, fit, size)
        fit_hash = hashlib.sha256(fit).hexdigest()
        layout = (
            f"transport=android-v4|page_bytes={PAGE}|natural_bytes={natural_size}|"
            f"image_bytes={size}|extra_zero_bytes={size - natural_size}\n"
            f"fit|offset=0x{PAGE:x}|size={len(fit)}|sha256={fit_hash}\n"
            "ramdisk_bytes=0|signature_bytes=0|os_version=0\n"
        )
        (bundle / "layout.log").write_text(layout)
        (bundle / "SOURCE").write_text(
            f"fit_sha256={fit_hash}\nmkbootimg_sha256={hashlib.sha256(args.mkbootimg.read_bytes()).hexdigest()}\n"
        )
        (bundle / "SHA256SUMS").write_text(f"{checksum}  {boot.name}\n")
        bundle.rename(args.output)
    print(layout, end="")


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        raise SystemExit(f"Marble FIT transport: {error}") from error
