#!/usr/bin/env python3
"""Pack a standalone Android v2 image for Marble U-Boot Fastboot."""

import argparse
import gzip
import hashlib
from pathlib import Path
import shutil
import stat
import struct
import subprocess
import sys
import tempfile


PAGE = 4096
FASTBOOT_LIMIT = 0x7000000
BOOTM_LIMIT = 0x8000000
CMDLINE = (
    "rdinit=/init rootfstype=ramfs panic=10 console=tty0 console=ttyMSM0,115200n8 "
    "earlycon loglevel=8 ignore_loglevel printk.devkmsg=on pstore.compress=none "
    "msm_geni_serial.con_enabled=0 clk_ignore_unused pd_ignore_unused "
    "regulator_ignore_unused fw_devlink=permissive pcie_aspm=off"
)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify_initramfs(path):
    with gzip.open(path, "rb") as archive:
        while header := archive.read(110):
            if len(header) != 110 or header[:6] not in (b"070701", b"070702"):
                raise ValueError("expected a gzip-compressed newc initramfs")
            mode = int(header[14:22], 16)
            size = int(header[54:62], 16)
            namesize = int(header[94:102], 16)
            name = archive.read(namesize)
            if name in (b"init\0", b"./init\0"):
                if stat.S_ISLNK(mode) or (stat.S_ISREG(mode) and mode & 0o111 and size):
                    return
                raise ValueError("initramfs /init is not executable")
            if name == b"TRAILER!!!\0":
                break
            archive.seek((-(110 + namesize) % 4) + size + (-size % 4), 1)
    raise ValueError("initramfs has no root /init")


def verify_image(image, kernel, ramdisk, dtb):
    payload = image.read_bytes()
    if payload[:8] != b"ANDROID!" or len(payload) > FASTBOOT_LIMIT:
        raise ValueError("image does not fit the pinned U-Boot Fastboot format or buffer")
    sizes = struct.unpack_from("<10I", payload, 8)
    kernel_size, kernel_addr, ramdisk_size, ramdisk_addr, second_size, second_addr, tags, page, version, _ = sizes
    recovery_size, recovery_offset, header_size, dtb_size, dtb_addr = struct.unpack_from("<IQIIQ", payload, 1632)
    if (page, version, header_size) != (PAGE, 2, 1660) or any((
        kernel_addr, ramdisk_addr, second_size, second_addr, tags, recovery_size, recovery_offset, dtb_addr,
    )):
        raise ValueError("unexpected Android v2 header or fixed physical address")
    offset = PAGE
    layout = [f"format=android-v2|page={page}|header_bytes={header_size}|image_bytes={len(payload)}",
              "addresses=uboot-runtime-allocation|header_addresses=0"]
    for name, path, size in (("kernel_gzip", kernel, kernel_size), ("initramfs", ramdisk, ramdisk_size),
                             ("dtb", dtb, dtb_size)):
        data = path.read_bytes()
        if size != len(data) or payload[offset:offset + size] != data:
            raise ValueError(f"packed image {name} does not match its source")
        digest_hex = hashlib.sha256(data).hexdigest()
        layout.append(f"{name}|offset=0x{offset:x}|size={size}|sha256={digest_hex}")
        offset += size + (-size % PAGE)
    if offset != len(payload):
        raise ValueError("unexpected data after the embedded mainline DTB")
    return "\n".join(layout) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kernel_dir", type=Path, help="7.2.8 build output with Image and Marble DTB")
    parser.add_argument("initramfs", type=Path, help="gzip-compressed newc initramfs")
    parser.add_argument("mkbootimg", type=Path, help="AOSP mkbootimg.py")
    parser.add_argument("output", type=Path, help="new output directory")
    args = parser.parse_args()
    image = args.kernel_dir / "Image"
    dtb = args.kernel_dir / "sm8475-xiaomi-marble.dtb"
    release = (args.kernel_dir / "kernel.release").read_text().strip()
    if args.output.exists() or args.output.is_symlink():
        parser.error("output directory already exists")
    with image.open("rb") as stream:
        image_header = stream.read(64)
    if release != "7.2.8" or image_header[56:60] != b"ARM\x64" or image.stat().st_size > BOOTM_LIMIT:
        parser.error("expected a Marble 7.2.8 ARM64 Image within the pinned U-Boot bootm limit")
    compatible = subprocess.check_output(["fdtget", "-t", "s", dtb, "/", "compatible"], text=True).split()
    if not {"xiaomi,marble", "qcom,sm7475"}.issubset(compatible):
        parser.error("expected the mainline Marble DTB")
    verify_initramfs(args.initramfs)

    with tempfile.TemporaryDirectory(prefix=".marble-ram-boot-", dir=args.output.parent) as temp:
        work = Path(temp)
        packed_kernel = work / "Image.gz"
        with image.open("rb") as source, packed_kernel.open("wb") as target:
            # A compressed ARM64 image makes U-Boot use kernel_addr_r even with
            # Android's ignore-blob-address setting. The ramdisk starts in place.
            with gzip.GzipFile(filename="", mode="wb", fileobj=target, compresslevel=1, mtime=0) as archive:
                shutil.copyfileobj(source, archive)
        bundle = work / "bundle"
        bundle.mkdir()
        boot = bundle / "stage2-uboot-boot-mainline.img"
        subprocess.run([
            sys.executable, args.mkbootimg, "--header_version", "2", "--pagesize", str(PAGE),
            "--board", "marble", "--base", "0", "--kernel_offset", "0", "--ramdisk_offset", "0",
            "--second_offset", "0", "--tags_offset", "0", "--dtb_offset", "0", "--cmdline", CMDLINE,
            "--kernel", packed_kernel, "--ramdisk", args.initramfs, "--dtb", dtb, "-o", boot,
        ], check=True)
        layout = verify_image(boot, packed_kernel, args.initramfs, dtb)
        (bundle / "layout.log").write_text(layout)
        (bundle / "SOURCE").write_text(
            f"release={release}\nkernel_sha256={digest(image)}\n"
            f"dtb_sha256={digest(dtb)}\ninitramfs_sha256={digest(args.initramfs)}\n"
            f"mkbootimg_sha256={digest(args.mkbootimg)}\n"
        )
        (bundle / "SHA256SUMS").write_text(f"{digest(boot)}  {boot.name}\n")
        bundle.rename(args.output)
    print(layout, end="")


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        raise SystemExit(f"marble RAM boot: {error}") from error
