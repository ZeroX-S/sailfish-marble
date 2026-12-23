#!/usr/bin/env python3
"""Build a U-Boot FIT for a matched Marble kernel and RAM initramfs."""

import argparse
import gzip
import hashlib
import mmap
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile


BOOTARGS = (
    "rdinit=/init rootfstype=ramfs panic=10 console=tty0 console=ttyMSM0,115200n8 "
    "earlycon loglevel=8 ignore_loglevel printk.devkmsg=on pstore.compress=none "
    "msm_geni_serial.con_enabled=0 clk_ignore_unused pd_ignore_unused "
    "regulator_ignore_unused fw_devlink=permissive pcie_aspm=off"
)
FASTBOOT_BUFFER = 0x7000000
IMAGE_LOAD_LIMIT = 0x8000000
PANEL_NODE = "/soc@0/display-subsystem@ae00000/dsi@ae94000/panel@0"
PANEL_02 = "xiaomi,marble-m16t-36-02-0a"
PANEL_0B = "xiaomi,marble-m16t-36-0d-0b"
# The stock 1.250 V nominal falls between two selector values on pm8350b_l1.
PANEL_0B_VDDD_UV = 1_248_000
RTC_NODE = "/soc@0/spmi@c400000/pmic@0/rtc@6100"


def verify_kgsl_device_tree(blob, *, require_model=False):
    props = fit_properties(blob)
    gpu = "/soc@0/gpu@3d00000/"
    # Historical transports omit this field. Require it on new KGSL builds
    # and reject any conflicting value when checking a historical transport.
    model = props.get(gpu + "qcom,gpu-model")
    if (require_model or model is not None) and model != b"Adreno725v1\0":
        raise ValueError("Marble KGSL requires the Adreno725v1 model")
    for name, value in (
        ("compatible", b"qcom,adreno-gpu-gen7-4-0\0qcom,adreno\0"),
        ("qcom,chipid", struct.pack(">I", 0x07030002)),
        ("status", b"okay\0"),
        ("zap-shader/firmware-name", b"a730_zap.mdt\0"),
        ("interconnect-names", b"gfx-mem\0"),
    ):
        if props.get(gpu + name) != value:
            raise ValueError(f"KGSL FIT has an unexpected GPU property {name}")
    if props.get("/soc@0/gmu@3d6a000/compatible") != b"qcom,adreno-gmu-730.1\0qcom,adreno-gmu\0":
        raise ValueError("KGSL FIT has an unexpected GMU")
    paths = ("/soc@0/interconnect@19100000/phandle", "/interconnect-1/phandle")
    if any(len(props.get(path, b"")) != 4 for path in paths):
        raise ValueError("KGSL FIT is missing the expected interconnect providers")
    gem, memory = (struct.unpack(">I", props[path])[0] for path in paths)
    if props.get(gpu + "interconnects") != struct.pack(">6I", gem, 3, 7, memory, 1, 7):
        raise ValueError("KGSL FIT has an unexpected GPU interconnect route")
    for rate in (220, 285, 324, 364, 439, 515, 580):
        cap = props.get(f"{gpu}opp-table/opp-{rate}000000/opp-peak-kBps", b"")
        if len(cap) != 4 or struct.unpack(">I", cap)[0] == 0:
            raise ValueError(f"KGSL FIT is missing a bandwidth vote at {rate} MHz")
    bootargs = bytes(props.get("/chosen/bootargs", b"")).rstrip(b"\0").decode()
    for name in ("msm.skip_gpu", "msm.separate_gpu_kms", "msm.marble_sde_compat"):
        choices = [word for word in bootargs.split() if word.partition("=")[0] == name]
        if choices != [f"{name}=1"]:
            raise ValueError(f"KGSL FIT requires one {name}=1 boot argument")


def panel_vddd_node(props):
    supply = props.get(f"{PANEL_NODE}/vddd-supply", b"")
    paths = [key.removesuffix("/phandle") for key, value in props.items()
             if key.endswith("/phandle") and value == supply]
    if len(supply) != 4 or len(paths) != 1 or props.get(f"{paths[0]}/regulator-name") != b"pm8350b_l1\0":
        raise ValueError("Marble panel VDDD must reference pm8350b_l1")
    return paths[0]


def verify_panel_0b_device_tree(blob):
    props = fit_properties(blob)
    if props.get(f"{PANEL_NODE}/compatible") != PANEL_0B.encode() + b"\0":
        raise ValueError("Expected the Marble M16T 36 0d 0b panel")
    rail = panel_vddd_node(props)
    if any(props.get(f"{rail}/regulator-{limit}-microvolt") != struct.pack(">I", PANEL_0B_VDDD_UV)
           for limit in ("min", "max")):
        raise ValueError(f"The Marble M16T 36 0d 0b VDDD rail requires {PANEL_0B_VDDD_UV} µV")


def verify_rtc_read_at_boot(blob):
    props = fit_properties(blob)
    if (props.get(f"{RTC_NODE}/compatible") != b"qcom,pmk8350-rtc\0" or
            props.get(f"{RTC_NODE}/status") != b"okay\0"):
        raise ValueError("The FIT must enable the Marble PMK8350 RTC")
    if any(f"{RTC_NODE}/{name}" in props for name in
           ("allow-set-time", "nvmem-cells", "nvmem-cell-names", "qcom,uefi-rtc-info")):
        raise ValueError("The Marble RTC must omit writable time and offset support")


def prepare_panel_0b_device_tree(dtb):
    props = fit_properties(dtb.read_bytes())
    if props.get(f"{PANEL_NODE}/compatible") != PANEL_02.encode() + b"\0":
        raise ValueError("Expected the base Marble M16T 36 02 0a device tree")
    rail = panel_vddd_node(props)
    for limit in ("min", "max"):
        prop = f"regulator-{limit}-microvolt"
        if props.get(f"{rail}/{prop}") != struct.pack(">I", 1_200_000):
            raise ValueError("Unexpected base Marble panel VDDD voltage")
        subprocess.run(["fdtput", "-t", "u", dtb, rail, prop, str(PANEL_0B_VDDD_UV)], check=True)
    subprocess.run(["fdtput", "-t", "s", dtb, PANEL_NODE, "compatible", PANEL_0B], check=True)
    verify_panel_0b_device_tree(dtb.read_bytes())


def select_goodix_falling_edge(dtb):
    props = fit_properties(dtb)
    touch = [key.removesuffix("/compatible") for key, value in props.items()
             if key.endswith("/compatible") and value == b"goodix,gt9916\0"]
    if len(touch) != 1 or not touch[0].startswith("/soc@0/geniqup@9c0000/spi@990000/"):
        raise ValueError("expected one physical Marble GT9916 SPI touchscreen")
    irq = props[f"{touch[0]}/interrupts"]
    if irq != struct.pack(">II", 21, 8):
        raise ValueError("expected GPIO21 with the level-low IRQ")
    irq[:] = struct.pack(">II", 21, 2)
    return touch[0]


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify_legacy_inputs(image, release, bootargs):
    """The generic RAM builder starts with an unmodified 7.2.8 board.

    The v10 overlay root needs its own complete board, matching early modules,
    and a fixed-size envelope. A kernel.release copied by hand cannot establish
    that the input is a legacy Image.
    """
    if any(token.partition("=")[0] == "marble.hardware_policy" for token in bootargs.split()):
        raise ValueError("hardware-policy trials require the board-preserving trial builder")
    with image.open("rb") as fp, mmap.mmap(fp.fileno(), 0, access=mmap.ACCESS_READ) as blob:
        releases = set(re.findall(rb"Linux version ([^\x00\s]{1,128}) \(", blob))
    if release != "7.2.8" or releases != {release.encode()}:
        raise ValueError("the Image banner must match the legacy 7.2.8 kernel.release")


def component(name, path, kind, compression, extra=""):
    sha256 = " ".join(f"{byte:02x}" for byte in bytes.fromhex(digest(path)))
    os = 'os = "linux";' if kind != "flat_dt" else ""
    return f"""        {name} {{
            description = "Marble {name}";
            data = /incbin/("{path.name}");
            type = "{kind}";
            arch = "arm64";
            {os}
            compression = "{compression}";
            {extra}
            hash-1 {{ algo = "sha256"; value = [{sha256}]; }};
        }};
"""


def fit_properties(blob):
    magic, total, cursor, strings = struct.unpack_from(">IIII", blob)
    if magic != 0xD00DFEED or total != len(blob):
        raise ValueError("invalid FIT header")
    stack = []
    properties = {}
    while cursor < strings:
        token, = struct.unpack_from(">I", blob, cursor)
        cursor += 4
        if token == 1:  # FDT_BEGIN_NODE
            end = blob.index(0, cursor)
            stack.append(blob[cursor:end].decode())
            cursor = (end + 4) & ~3
        elif token == 2:  # FDT_END_NODE
            stack.pop()
        elif token == 3:  # FDT_PROP
            size, name_offset = struct.unpack_from(">II", blob, cursor)
            cursor += 8
            begin = strings + name_offset
            name = blob[begin:blob.index(0, begin)].decode()
            properties["/".join([*stack, name])] = memoryview(blob)[cursor:cursor + size]
            cursor = (cursor + size + 3) & ~3
        elif token == 9:  # FDT_END
            return properties
        elif token != 4:  # FDT_NOP (padding)
            break
    raise ValueError("invalid FIT structure")


def verify_fit(image, components, address):
    props = fit_properties(image.read_bytes())
    config = "/configurations/marble/"
    expected = {
        "/#address-cells": struct.pack(">I", 2),
        "/configurations/default": b"marble\0",
        f"{config}kernel": b"kernel\0",
        f"{config}ramdisk": b"ramdisk\0",
        f"{config}fdt": b"fdt\0",
        "/images/kernel/load": struct.pack(">Q", address),
        "/images/kernel/entry": struct.pack(">Q", address),
    }
    if any(props.get(key) != val for key, val in expected.items()):
        raise ValueError("unexpected FIT configuration or kernel address")
    rows = [f"configuration=marble|load=0x{address:x}|entry=0x{address:x}|bytes={image.stat().st_size}"]
    for name, path, kind, compression in components:
        node = f"/images/{name}/"
        checksum = hashlib.sha256(props[f"{node}data"]).digest()
        if (props[f"{node}hash-1/algo"] != b"sha256\0" or
                props[f"{node}hash-1/value"] != checksum or checksum.hex() != digest(path) or
                props[f"{node}arch"] != b"arm64\0" or
                props[f"{node}type"] != kind.encode() + b"\0" or
                props[f"{node}compression"] != compression.encode() + b"\0"):
            raise ValueError(f"unexpected FIT {name} type, compression or payload hash")
        rows.append(f"{name}|type={kind}|compression={compression}|sha256={checksum.hex()}")
    return "\n".join(rows) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kernel_dir", type=Path)
    parser.add_argument("initramfs", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--load-address", type=lambda value: int(value, 0), required=True,
                        help="kernel_addr_r measured on the target U-Boot build")
    parser.add_argument("--bootargs", default=BOOTARGS)
    parser.add_argument("--kgsl", action="store_true",
                        help="prepare and validate the Marble vendor KGSL device tree")
    parser.add_argument("--panel-0d-0b", action="store_true",
                        help="select the stock M16T 36 0d 0b panel and its nearest VDDD selector")
    parser.add_argument("--goodix-falling-edge", action="store_true",
                        help="select the stock falling-edge trigger for the Marble GT9916")
    args = parser.parse_args()
    address = args.load_address
    if not 0 < address < 2**64 or address % 0x200000:
        parser.error("load address must be a 2-MiB-aligned 64-bit address")
    if args.output.exists() or args.output.is_symlink():
        parser.error("output directory already exists")
    image = args.kernel_dir / "Image"
    release = (args.kernel_dir / "kernel.release").read_text().strip()
    source_dtb = args.kernel_dir / "sm8475-xiaomi-marble.dtb"
    with image.open("rb") as stream:
        arm64_header = stream.read(64)
    if (release != "7.2.8" or arm64_header[56:60] != b"ARMd" or image.stat().st_size > IMAGE_LOAD_LIMIT or
            struct.unpack_from("<Q", arm64_header, 8)[0] != 0):
        parser.error("expected the raw Marble 7.2.8 ARM64 Image with zero text offset")
    try:
        verify_legacy_inputs(image, release, args.bootargs)
    except ValueError as exc:
        parser.error(str(exc))
    if args.panel_0d_0b and PANEL_0B.encode() + b"\0" not in image.read_bytes():
        parser.error("kernel Image lacks the M16T 36 0d 0b panel driver")
    with gzip.open(args.initramfs, "rb") as stream:
        if stream.read(6) not in (b"070701", b"070702"):
            parser.error("expected a gzip-compressed newc initramfs")
    compatible = subprocess.check_output(["fdtget", "-t", "s", source_dtb, "/", "compatible"], text=True).split()
    if not {"xiaomi,marble", "qcom,sm7475"}.issubset(compatible):
        parser.error("expected the mainline Marble DTB")

    with tempfile.TemporaryDirectory(prefix=".marble-fit-", dir=args.output.parent) as directory:
        work = Path(directory)
        bundle = work / "bundle"
        bundle.mkdir()
        kernel, ramdisk, dtb = (work / name for name in ("Image.gz", "initramfs.cpio.gz", "marble.dtb"))
        with image.open("rb") as src, kernel.open("wb") as dst:
            with gzip.GzipFile(filename="", mode="wb", compresslevel=1, fileobj=dst, mtime=0) as gz:
                shutil.copyfileobj(src, gz)
        shutil.copyfile(args.initramfs, ramdisk)
        if args.kgsl:
            prepare = Path(__file__).resolve().parent / "kgsl-7.2.8" / "prepare-dtb.sh"
            subprocess.run(["bash", prepare, source_dtb, dtb], check=True)
        else:
            shutil.copyfile(source_dtb, dtb)
        if args.panel_0d_0b:
            prepare_panel_0b_device_tree(dtb)
        if args.goodix_falling_edge:
            tree = bytearray(dtb.read_bytes())
            select_goodix_falling_edge(tree)
            dtb.write_bytes(tree)
        subprocess.run(["fdtput", "-t", "s", dtb, "/chosen", "bootargs", args.bootargs], check=True)
        if args.kgsl:
            verify_kgsl_device_tree(dtb.read_bytes(), require_model=True)
        boot = bundle / "stage2-uboot-fit-mainline.itb"
        parts = (("kernel", kernel, "kernel", "gzip"), ("ramdisk", ramdisk, "ramdisk", "none"),
                 ("fdt", dtb, "flat_dt", "none"))
        cells = f"<0x{address >> 32:08x} 0x{address & 0xFFFFFFFF:08x}>"
        its = '/dts-v1/;\n\n/ {\n    description = "Marble native 7.2.8 RAM boot";\n'
        its += '    #address-cells = <2>;\n    timestamp = <0>;\n    images {\n'
        its += component(*parts[0], extra=f"load = {cells}; entry = {cells};")
        its += "".join(component(*entry) for entry in parts[1:])
        its += '''    };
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
'''
        (work / "boot.its").write_text(its)
        subprocess.run(["dtc", "-I", "dts", "-O", "dtb", "-o", boot.resolve(), "boot.its"], cwd=work, check=True)
        if boot.stat().st_size > FASTBOOT_BUFFER:
            parser.error("FIT exceeds the pinned U-Boot Fastboot buffer")
        layout = verify_fit(boot, parts, address)
        (bundle / "layout.log").write_text(layout)
        (bundle / "SOURCE").write_text(
            f"release={release}\nkernel_sha256={digest(image)}\n"
            f"source_dtb_sha256={digest(source_dtb)}\ninitramfs_sha256={digest(ramdisk)}\n"
            f"bootargs={args.bootargs}\n" + (f"panel={PANEL_0B}\n" if args.panel_0d_0b else "")
            + ("goodix_irq=falling-edge\n" if args.goodix_falling_edge else "")
        )
        (bundle / "SHA256SUMS").write_text(f"{digest(boot)}  {boot.name}\n")
        bundle.rename(args.output)
    print(layout, end="")


if __name__ == "__main__":
    main()
