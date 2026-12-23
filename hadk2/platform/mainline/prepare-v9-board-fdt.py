#!/usr/bin/env python3
"""Build Marble's V9 FDT from fingerprinted vendor_boot and dtbo images."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import tempfile

from repack_marble_fit import HERE, load


MODEL = "Marble based on Qualcomm Technologies, Inc SM7475"
COMPATIBLE = ["qcom,ukee-mtp", "qcom,ukee", "qcom,mtp"]
PROFILE = "ukee-marble-matched-v1"


def sha(path):
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def properties(blob):
    return load(HERE / "build-fit-ram-boot.py").fit_properties(blob)


def text(props, name):
    return bytes(props.get(name, b"")).rstrip(b"\0").decode().split("\0")


def vendor_trees(path):
    with path.open("rb") as handle:
        header = handle.read(4096)
        if header[:8] != b"VNDRBOOT" or struct.unpack_from("<I", header, 8)[0] != 4:
            raise ValueError("expected the V9 Android vendor_boot v4 image")
        page = struct.unpack_from("<I", header, 12)[0]
        ramdisk = struct.unpack_from("<I", header, 24)[0]
        header_size, size = struct.unpack_from("<II", header, 2096)
        if page != 4096 or not 2128 <= header_size <= page or not 40 <= size <= 16 * 1024 * 1024:
            raise ValueError("unexpected V9 vendor_boot layout")
        align = lambda value: (value + page - 1) // page * page
        handle.seek(align(header_size) + align(ramdisk))
        blob = handle.read(size)
    trees = []
    offset = 0
    while offset + 40 <= len(blob):
        magic, length = struct.unpack_from(">II", blob, offset)
        if magic != 0xD00DFEED or not 40 <= length <= len(blob) - offset:
            raise ValueError("invalid concatenated vendor FDT")
        trees.append(blob[offset:offset + length])
        offset += length
    if offset != len(blob):
        raise ValueError("trailing vendor FDT data")
    return trees


def overlay_trees(path):
    with path.open("rb") as handle:
        magic, total, header_size, stride, count, offset, page, version = struct.unpack(">8I", handle.read(32))
        if (magic != 0xD7B7AB1E or header_size != 32 or stride != 32 or
                not 1 <= count <= 256 or page != 4096 or version != 0):
            raise ValueError("unexpected V9 DTBO table")
        if offset < header_size or offset + stride * count > total or total > path.stat().st_size:
            raise ValueError("invalid V9 DTBO table bounds")
        handle.seek(offset)
        table = handle.read(stride * count)
        trees = []
        for index in range(count):
            size, start = struct.unpack_from(">II", table, index * stride)
            if not 40 <= size <= 2 * 1024 * 1024 or start + size > total:
                raise ValueError("invalid V9 DTBO entry bounds")
            handle.seek(start)
            blob = handle.read(size)
            if struct.unpack_from(">II", blob) != (0xD00DFEED, len(blob)):
                raise ValueError("invalid V9 DTBO entry")
            trees.append(blob)
    return trees


def validate_board(blob):
    props = properties(blob)
    if text(props, "/model") != [MODEL] or text(props, "/compatible") != COMPATIBLE:
        raise ValueError("V9 FDT is not the Marble/Ukee board")
    if len(blob) + 0x10000 > 0x200000:
        raise ValueError("V9 FDT exceeds the reserved loader buffer")
    for name in ("kaslr-seed", "rng-seed", "linux,initrd-start", "linux,initrd-end"):
        if "/chosen/" + name in props:
            raise ValueError("V9 board FDT contains volatile boot state")
    return props


def build(vendor, dtbo, fingerprints, output):
    if output.exists() or output.is_symlink():
        raise ValueError("V9 FDT output must be a new directory")
    validator = load(HERE / "run-post-usb-halium.py")
    expected = validator.boot_fingerprints(fingerprints.read_text())
    if sha(vendor) != expected["vendor_boot_b"] or sha(dtbo) != expected["dtbo_b"]:
        raise ValueError("V9 FDT inputs differ from the protected B fingerprints")
    bases = [(index, blob, properties(blob)) for index, blob in enumerate(vendor_trees(vendor))]
    boards = [(index, blob, properties(blob)) for index, blob in enumerate(overlay_trees(dtbo))]
    boards = [item for item in boards if text(item[2], "/model") == [MODEL] and
              text(item[2], "/compatible") == COMPATIBLE]
    if len(boards) != 1:
        raise ValueError("expected exactly one Marble board overlay")
    board_index, board_blob, board_props = boards[0]
    bases = [item for item in bases if text(item[2], "/compatible") == ["qcom,ukee"] and
             item[2].get("/qcom,msm-id") == board_props.get("/qcom,msm-id")]
    if len(bases) != 1:
        raise ValueError("expected exactly one matching Ukee SoC FDT")
    base_index, base_blob, _ = bases[0]
    with tempfile.TemporaryDirectory(prefix=".v9-board-fdt-", dir=output.parent) as name:
        work = Path(name)
        (work / "base.dtb").write_bytes(base_blob)
        (work / "board.dtbo").write_bytes(board_blob)
        merged = work / "v9-fdt.dtb"
        subprocess.run(["fdtoverlay", "-i", str(work / "base.dtb"), "-o", str(merged),
                        str(work / "board.dtbo")], check=True)
        # Qualcomm's overlay root contains board-selection metadata. libfdt
        # applies fragments, so copy these root properties explicitly as well.
        for prop, values in (("model", [MODEL]), ("compatible", COMPATIBLE)):
            subprocess.run(["fdtput", "-t", "s", str(merged), "/", prop, *values], check=True)
        for prop in ("qcom,msm-id", "qcom,board-id", "qcom,pmic-id", "qcom,pmic-id-size", "xiaomi,miboard-id"):
            value = bytes(board_props.get("/" + prop, b""))
            if value:
                if len(value) % 4 or len(value) > 4096:
                    raise ValueError("invalid numeric board metadata")
                cells = [f"{word:x}" for word in struct.unpack(">" + "I" * (len(value) // 4), value)]
                subprocess.run(["fdtput", "-t", "x", str(merged), "/", prop, *cells], check=True)
        props = properties(merged.read_bytes())
        for prop in ("kaslr-seed", "rng-seed", "linux,initrd-start", "linux,initrd-end"):
            if "/chosen/" + prop in props:
                subprocess.run(["fdtput", "-d", str(merged), "/chosen", prop], check=True)
        blob = merged.read_bytes()
        validate_board(blob)
        output.mkdir()
        (output / "v9-fdt.dtb").write_bytes(blob)
        source = {"format": PROFILE, "vendor_boot_b_sha256": expected["vendor_boot_b"],
                  "dtbo_b_sha256": expected["dtbo_b"], "base_index": base_index,
                  "overlay_index": board_index, "model": MODEL, "compatible": COMPATIBLE,
                  "fdt_sha256": sha(merged), "fdt_bytes": len(blob),
                  "base_sha256": hashlib.sha256(base_blob).hexdigest(),
                  "overlay_sha256": hashlib.sha256(board_blob).hexdigest()}
        (output / "v9-fdt.SOURCE.json").write_text(json.dumps(source, indent=2) + "\n")
        (output / "SHA256SUMS").write_text("".join(f"{sha(output / filename)}  {filename}\n"
            for filename in ("v9-fdt.dtb", "v9-fdt.SOURCE.json")))
    print(f"marble_v9_board_fdt=ready|base_index={base_index}|overlay_index={board_index}|profile={PROFILE}|scope=artifact-integrity")
    return source


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("vendor_boot", type=Path)
    parser.add_argument("dtbo", type=Path)
    parser.add_argument("v9_fingerprints", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        build(args.vendor_boot, args.dtbo, args.v9_fingerprints, args.output)
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        parser.exit(1, f"marble_v9_board_fdt=blocked|reason={error}\n")
