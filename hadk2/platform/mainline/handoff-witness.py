#!/usr/bin/env python3
"""Pack a tiny ARM64 entry witness using the proven Marble FIT addresses."""

import argparse
import gzip
from pathlib import Path
import runpy
import struct
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
LOAD = 0xA76400000
helpers = runpy.run_path(str(HERE / "build-fit-ram-boot.py"))


def raw_text(elf):
    if elf[:6] != b"\x7fELF\x02\x01" or struct.unpack_from("<H", elf, 18)[0] != 183:
        raise ValueError("Expected an ELF64 AArch64 object")
    table, = struct.unpack_from("<Q", elf, 40)
    stride, count, string_index = struct.unpack_from("<HHH", elf, 58)
    sections = [struct.unpack_from("<IIQQQQIIQQ", elf, table + stride * i) for i in range(count)]
    string_offset = sections[string_index][4]
    for section in sections:
        if section[1] in (4, 9) and section[5]:
            raise ValueError("Witness must not require relocations")
        start = string_offset + section[0]
        if elf[start:elf.index(0, start)] == b".text":
            offset, length = section[4:6]
            image = elf[offset:offset + length]
            if image[56:60] != b"ARMd" or struct.unpack_from("<Q", image, 16)[0] != length:
                raise ValueError("Invalid witness ARM64 header")
            return image
    raise ValueError("Witness object has no text")


def get_prop(dtb, node, name, datatype):
    return subprocess.check_output(["fdtget", "-t", datatype, dtb, node, name], text=True).split()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference_fit", type=Path, help="Previously prepared Marble FIT")
    parser.add_argument("mkbootimg", type=Path, help="AOSP Python mkbootimg")
    parser.add_argument("output", type=Path, help="New handoff-witness output directory")
    parser.add_argument("--clang", default="clang")
    parser.add_argument("--hold-seconds", type=int, default=4, metavar="SECONDS",
                        help="Hold the framebuffer marker for 1–60 seconds (default: 4)")
    parser.add_argument("--pmsg-confirmed-no-ecc", action="store_true",
                        help="Enable PMSG append only after confirming installed v9 has no ECC")
    args = parser.parse_args()
    if not 1 <= args.hold_seconds <= 60:
        parser.error("--hold-seconds must be between 1 and 60")
    if args.output.exists() or args.output.is_symlink():
        parser.error("Output already exists")
    props = helpers["fit_properties"](args.reference_fit.read_bytes())
    address = struct.pack(">Q", LOAD)
    if any(props[f"/images/kernel/{field}"] != address for field in ("load", "entry")):
        raise ValueError("Reference FIT uses an unexpected runtime kernel address")

    with tempfile.TemporaryDirectory(prefix="handoff-witness-", dir=args.output.parent) as temp:
        work = Path(temp)
        bundle = work / "output"
        bundle.mkdir()
        obj = work / "witness.o"
        subprocess.run([args.clang, "--target=aarch64-none-elf", "-c",
                        f"-DWITNESS_PMSG={int(args.pmsg_confirmed_no_ecc)}",
                        f"-DWITNESS_HOLD_SECONDS={args.hold_seconds}",
                        HERE / "handoff-witness.S", "-o", obj], check=True)
        image = raw_text(obj.read_bytes())
        (bundle / "handoff-witness-Image").write_bytes(image)
        kernel = work / "witness.gz"
        kernel.write_bytes(gzip.compress(image, mtime=0))
        ramdisk, dtb = work / "ramdisk.gz", work / "marble.dtb"
        for name, path in (("ramdisk", ramdisk), ("fdt", dtb)):
            node = f"/images/{name}"
            data = props[node + "/data"]
            if helpers["hashlib"].sha256(data).digest() != props[node + "/hash-1/value"]:
                raise ValueError(f"Reference FIT {name} digest mismatch")
            path.write_bytes(data)
        framebuffer = "/chosen/framebuffer@b8000000"
        for key, expected in (("reg", ["0", "b8000000", "0", "2b00000"]),
                              ("width", ["438"]), ("height", ["960"]), ("stride", ["10e0"])):
            if get_prop(dtb, framebuffer, key, "x") != expected:
                raise ValueError(f"Unexpected framebuffer {key}")
        if get_prop(dtb, framebuffer, "format", "s") != ["a8r8g8b8"]:
            raise ValueError("Unexpected framebuffer format")

        parts = (("kernel", kernel, "kernel", "gzip"), ("ramdisk", ramdisk, "ramdisk", "none"),
                 ("fdt", dtb, "flat_dt", "none"))
        cells = f"<0x{LOAD >> 32:08x} 0x{LOAD & 0xFFFFFFFF:08x}>"
        components = helpers["component"](*parts[0], extra=f"load = {cells}; entry = {cells};")
        components += "".join(helpers["component"](*part) for part in parts[1:])
        its = work / "witness.its"
        its.write_text('/dts-v1/; / { description = "Marble ARM64 entry witness"; #address-cells = <2>; '
                       'timestamp = <0>; images {\n' + components +
                       '}; configurations { default = "marble"; marble { description = "Entry witness"; '
                       'kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; }; }; };\n')
        fit = bundle / "handoff-witness.itb"
        subprocess.run(["dtc", "-I", "dts", "-O", "dtb", "-o", fit.resolve(), its.name],
                       cwd=work, check=True)
        (bundle / "handoff-witness-layout.log").write_text(helpers["verify_fit"](fit, parts, LOAD))
        envelope = bundle / "handoff-witness-fit-envelope-v4.img"
        subprocess.run(["python3", args.mkbootimg, "--header_version", "4", "--pagesize", "4096",
                        "--kernel", fit, "-o", envelope], check=True)
        raw = envelope.read_bytes()
        if raw[:8] != b"ANDROID!" or struct.unpack_from("<I", raw, 40)[0] != 4 or raw[4096:4096 + fit.stat().st_size] != fit.read_bytes():
            raise ValueError("Expected the exact FIT at offset 0x1000 in Android v4 envelope")
        (bundle / "handoff-witness-SHA256SUMS").write_text(
            "".join(f"{helpers['digest'](file)}  {file.name}\n" for file in (envelope, fit, bundle / "handoff-witness-Image"))
        )
        bundle.rename(args.output)
    print(f"marble_handoff_witness=packed|image_bytes={len(image)}|pmsg={int(args.pmsg_confirmed_no_ecc)}"
          f"|hold_seconds={args.hold_seconds}")


if __name__ == "__main__":
    main()
