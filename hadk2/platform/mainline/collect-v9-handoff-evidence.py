#!/usr/bin/env python3
"""Read native V9 boot inputs and upload a bounded private archive over USB."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import struct
import tarfile
from urllib.request import ProxyHandler, Request, build_opener


def read_bounded(path, maximum):
    with path.open("rb") as handle:
        data = handle.read(maximum + 1)
    if len(data) > maximum:
        raise ValueError("evidence file exceeds its bound: " + path.name)
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("boot_id")
    parser.add_argument("run")
    args = parser.parse_args()
    if (os.geteuid() != 0 or os.uname().release != "5.10.245-gki-g992742f9cdcc" or
            not re.fullmatch(r"[a-f0-9]{32}", args.run) or
            Path("/proc/sys/kernel/random/boot_id").read_text().strip() != args.boot_id):
        raise ValueError("native V9 boot identity differs")
    model = Path("/proc/device-tree/model").read_bytes().rstrip(b"\0\n")
    if model != b"Marble based on Qualcomm Technologies, Inc SM7475":
        raise ValueError("native Marble model differs")
    files = {}
    with Path("/dev/disk/by-partlabel/boot_b").open("rb") as handle:
        header = handle.read(4096)
        if header[:8] != b"ANDROID!" or struct.unpack_from("<I", header, 40)[0] != 4:
            raise ValueError("native B boot header differs")
        kernel, ramdisk = struct.unpack_from("<II", header, 8)
        if not 0 < kernel < 128 * 1024 * 1024 or not 0 < ramdisk < 24 * 1024 * 1024:
            raise ValueError("native B boot sizes exceed bounds")
        handle.seek(4096 + (kernel + 4095) // 4096 * 4096)
        files["boot-b-header.bin"] = header
        files["boot-b-ramdisk.bin"] = handle.read(ramdisk)
        if len(files["boot-b-ramdisk.bin"]) != ramdisk:
            raise ValueError("short native B ramdisk")
    with Path("/dev/disk/by-partlabel/vendor_boot_b").open("rb") as handle:
        header = handle.read(4096)
        if header[:8] != b"VNDRBOOT" or struct.unpack_from("<I", header, 8)[0] != 4:
            raise ValueError("native B vendor boot header differs")
        page = struct.unpack_from("<I", header, 12)[0]
        vendor_ramdisk = struct.unpack_from("<I", header, 24)[0]
        size, dtb = struct.unpack_from("<II", header, 2096)
        table = struct.unpack_from("<I", header, 2112)[0]
        bootconfig = struct.unpack_from("<I", header, 2124)[0]
        if page != 4096 or bootconfig > 1024 * 1024:
            raise ValueError("native vendor bootconfig bounds differ")
        align = lambda value: (value + page - 1) // page * page
        handle.seek(align(size) + align(vendor_ramdisk) + align(dtb) + align(table))
        files["vendor-boot-b-header.bin"] = header
        files["vendor-boot-b-bootconfig.bin"] = handle.read(bootconfig)
        if len(files["vendor-boot-b-bootconfig.bin"]) != bootconfig:
            raise ValueError("short vendor bootconfig")
    for name, path, maximum in (
        ("live-fdt.dtb", Path("/sys/firmware/fdt"), 4 * 1024 * 1024),
        ("proc-cmdline.txt", Path("/proc/cmdline"), 64 * 1024),
        ("proc-bootconfig.txt", Path("/proc/bootconfig"), 1024 * 1024),
    ):
        if path.is_file():
            files[name] = read_bounded(path, maximum)
    for path in Path("/sys/fs/pstore").glob("*"):
        if re.fullmatch(r"(?:console|dmesg)-ramoops-[0-9]+", path.name) and path.is_file():
            files["pstore/" + path.name] = read_bounded(path, 2 * 1024 * 1024)
    files["SOURCE.json"] = (json.dumps({"boot_id": args.boot_id, "kernel": os.uname().release,
        "mode": "read-only-native-boot-inputs", "boot_b_kernel_bytes": kernel,
        "boot_b_ramdisk_bytes": ramdisk, "vendor_bootconfig_bytes": bootconfig}, indent=2) + "\n").encode()
    files["SHA256SUMS"] = "".join(f"{hashlib.sha256(data).hexdigest()}  {name}\n"
        for name, data in sorted(files.items())).encode()
    output = io.BytesIO()
    with tarfile.open(fileobj=output, mode="w:gz") as archive:
        for name, data in sorted(files.items()):
            entry = tarfile.TarInfo(name)
            entry.size = len(data)
            entry.mode = 0o600
            archive.addfile(entry, io.BytesIO(data))
    data = output.getvalue()
    if len(data) > 32 * 1024 * 1024:
        raise ValueError("private evidence archive exceeds transfer bound")
    request = Request(f"http://192.168.231.2:18082/{args.run}/native-handoff.tar.gz",
                      data=data, method="PUT", headers={"Content-Type": "application/octet-stream"})
    with build_opener(ProxyHandler({})).open(request, timeout=45) as response:
        if response.status != 201:
            raise ValueError("private USB receiver rejected evidence")
    print(f"marble_v9_handoff_evidence=ready|boot_id={args.boot_id}|sha256={hashlib.sha256(data).hexdigest()}|bytes={len(data)}|files={len(files)}|device-writes=none")


if __name__ == "__main__":
    main()
