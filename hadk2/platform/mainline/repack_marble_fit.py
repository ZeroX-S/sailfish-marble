"""Repack a verified Marble Android v4 transport with a board-specific FDT overlay."""

import gzip
import hashlib
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
import struct
import shutil
import subprocess
import sys
import tempfile


HERE = Path(__file__).resolve().parent
IMAGE = "stage2-fit-transport-v4.img"
FDT_DATA = "/images/fdt/data"
FDT_HASH = "/images/fdt/hash-1/value"
KERNEL_DATA = "/images/kernel/data"
KERNEL_HASH = "/images/kernel/hash-1/value"
RAMDISK_DATA = "/images/ramdisk/data"
RAMDISK_HASH = "/images/ramdisk/hash-1/value"


def load(path):
    spec = spec_from_file_location(path.stem, path)
    module = module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def get(tree, node, key, kind="s"):
    return subprocess.check_output(["fdtget", "-t", kind, tree, node, key], text=True).strip()


def overlay(work, baseline, output, source, symbols):
    dtbo = work / "marble.dtbo"
    subprocess.run(["dtc", "-@", "-I", "dts", "-O", "dtb", "-o", dtbo, source], check=True)
    subprocess.run(["fdtput", "-c", baseline, "/__symbols__"], check=True)
    for symbol, node in symbols:
        subprocess.run(["fdtput", "-t", "s", baseline, "/__symbols__", symbol, node], check=True)
    subprocess.run(["fdtoverlay", "-i", baseline, "-o", output, dtbo], check=True)
    subprocess.run(["fdtput", "-r", output, "/__symbols__"], check=True)


def repack(baseline, mkbootimg, output, transform, replacement_image=None,
           replacement_ramdisk=None, preserve_transport_size=True):
    fit = load(HERE / "build-fit-ram-boot.py")
    transport = load(HERE / "build-fit-transport.py")
    original = baseline.read_bytes()
    src_sha = hashlib.sha256(original).hexdigest()
    if len(original) < transport.PAGE or f"{src_sha}  {IMAGE}" not in (
            baseline.parent / "SHA256SUMS").read_text().splitlines():
        raise ValueError("baseline transport fails its manifest")
    length, = struct.unpack_from("<I", original, 8)
    old_fit = original[transport.PAGE:transport.PAGE + length]
    transport.verify_transport(baseline, old_fit, len(original))
    before = fit.fit_properties(old_fit)
    address, = struct.unpack(">Q", before["/images/kernel/load"])
    cells = f"<0x{address >> 32:08x} 0x{address & 0xFFFFFFFF:08x}>"

    with tempfile.TemporaryDirectory(prefix=".marble-repack-", dir=output.parent) as directory:
        work = Path(directory)
        kernel, ramdisk, dtb = (work / name for name in ("Image.gz", "initramfs.cpio.gz", "marble.dtb"))
        old_dtb = work / "baseline.dtb"
        for name, path in (("kernel", kernel), ("ramdisk", ramdisk), ("fdt", old_dtb)):
            data = before[f"/images/{name}/data"]
            if hashlib.sha256(data).digest() != before[f"/images/{name}/hash-1/value"]:
                raise ValueError(f"baseline FIT {name} checksum mismatch")
            path.write_bytes(data)

        expected_changes = {FDT_DATA, FDT_HASH}
        if replacement_image is not None:
            compression = 9 if replacement_ramdisk is not None else 1
            with replacement_image.open("rb") as image:
                header = image.read(64)
                if (len(header) != 64 or header[56:60] != b"ARMd" or
                        struct.unpack_from("<Q", header, 8)[0] != 0 or
                        replacement_image.stat().st_size > fit.IMAGE_LOAD_LIMIT):
                    raise ValueError("expected the raw Marble ARM64 Image with zero text offset")
                image.seek(0)
                with kernel.open("wb") as payload:
                    with gzip.GzipFile(filename="", mode="wb", compresslevel=compression,
                                       fileobj=payload, mtime=0) as zipped:
                        shutil.copyfileobj(image, zipped)
            if fit.PANEL_0B.encode() + b"\0" not in replacement_image.read_bytes():
                raise ValueError("replacement Image lacks the existing M16T panel driver")
            if kernel.read_bytes() != before[KERNEL_DATA]:
                expected_changes.update((KERNEL_DATA, KERNEL_HASH))

        if replacement_ramdisk is not None:
            data = replacement_ramdisk.read_bytes()
            if not data.startswith(b"\x1f\x8b") or len(data) < 64:
                raise ValueError("expected a compressed Marble bootstrap")
            if data != before[RAMDISK_DATA]:
                ramdisk.write_bytes(data)
                expected_changes.update((RAMDISK_DATA, RAMDISK_HASH))

        transform(work, old_dtb, dtb, fit)
        tree = dtb.read_bytes()
        fit.verify_kgsl_device_tree(tree)
        fit.verify_panel_0b_device_tree(tree)
        fit.verify_rtc_read_at_boot(tree)
        parts = (("kernel", kernel, "kernel", "gzip"), ("ramdisk", ramdisk, "ramdisk", "none"),
                 ("fdt", dtb, "flat_dt", "none"))
        descriptions = fit.component(*parts[0], extra=f"load = {cells}; entry = {cells};")
        descriptions += "".join(fit.component(*part) for part in parts[1:])
        (work / "boot.its").write_text('''/dts-v1/;
/ {
    description = "Marble native 7.2.8 RAM boot";
    #address-cells = <2>;
    timestamp = <0>;
    images {
''' + descriptions + '''    };
    configurations {
        default = "marble";
        marble {
            description = "Marble native 7.2.8 RAM boot";
            kernel = "kernel";
            ramdisk = "ramdisk";
            fdt = "fdt";
        };
    };
};
''')
        image = work / "marble.itb"
        subprocess.run(["dtc", "-I", "dts", "-O", "dtb", "-o", image, "boot.its"], cwd=work, check=True)
        fit.verify_fit(image, parts, address)
        after = fit.fit_properties(image.read_bytes())
        changed = {key for key in before if before[key] != after.get(key)}
        if before.keys() != after.keys() or changed != expected_changes:
            raise ValueError(f"unexpected FIT changes: {changed}")
        command = [sys.executable, HERE / "build-fit-transport.py", image, mkbootimg, output]
        if preserve_transport_size:
            command.extend(("--pad-to", str(len(original))))
        subprocess.run(command, check=True)
    return src_sha
