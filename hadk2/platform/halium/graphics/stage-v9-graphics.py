#!/usr/bin/env python3
"""Stage a small, CRC-checked graphics overlay for the Marble Halium RAM root."""

import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


KERNEL_RELEASE = "5.10.245-gki-g992742f9cdcc"
MODULE_ROOTS = (
    "gcc-waipio", "gcc-diwali", "qnoc-waipio", "qnoc-diwali", "gpucc-waipio",
    "dispcc-waipio", "dispcc-diwali", "qcom_dma_heaps", "msm_drm", "msm_kgsl",
    "spi-msm-geni", "xiaomi_touch", "goodix_core",
)
FIRMWARE_FILES = (
    "a730_sqe.fw", "a730_zap.b00", "a730_zap.b01", "a730_zap.b02",
    "a730_zap.elf", "a730_zap.mbn", "a730_zap.mdt", "gmu_gen70000.bin",
)
HERE = Path(__file__).resolve().parent
MARBLE = HERE.parent.parent


def key(module_name):
    return module_name.removesuffix(".ko").replace("-", "_")


def modinfo(field, module):
    return subprocess.check_output(["modinfo", "-F", field, module], text=True).strip()


def ordered_modules(tree):
    available = {}
    for path in sorted(tree.rglob("*.ko")):
        name = key(path.name)
        if name in available:
            raise ValueError(f"duplicate module: {path.name}")
        available[name] = path

    ordered = {}
    visiting = set()

    def visit(name):
        name = key(name)
        if name in ordered:
            return
        if name in visiting or name not in available:
            raise ValueError(f"missing or circular module dependency: {name}")
        visiting.add(name)
        module = available[name]
        if modinfo("vermagic", module).split()[0] != KERNEL_RELEASE:
            raise ValueError(f"not a production v9 module: {module}")
        pre, _, post = modinfo("softdep", module).partition("post:")
        for dependency in pre.removeprefix("pre:").split():
            visit(dependency)
        for dependency in filter(None, modinfo("depends", module).split(",")):
            visit(dependency)
        ordered[name] = module
        visiting.remove(name)
        for dependency in post.split():
            visit(dependency)

    for name in MODULE_ROOTS:
        visit(name)
    return ordered.values()


def check_module_crcs(modules, symvers, scratch):
    original = symvers.read_text()
    builtin = {row.split()[1] for row in original.splitlines() if row.strip()}
    published = {}
    required = {}
    module_files = scratch / "modules"
    module_files.mkdir()
    for module in modules:
        records = subprocess.check_output(["modprobe", "--show-modversions", module], text=True)
        for row in records.splitlines():
            _, symbol = row.split()
            if symbol not in builtin:
                if symbol not in published:
                    raise ValueError(f"module import lacks an earlier provider: {module.name}: {symbol}")
                required[symbol] = published[symbol]
        for row in subprocess.check_output(["nm", "-g", module], text=True).splitlines():
            fields = row.split()
            if len(fields) == 3 and fields[1] == "A" and fields[2].startswith("__crc_"):
                symbol = fields[2].removeprefix("__crc_")
                published[symbol] = int(fields[0], 16), module.name
        (module_files / module.name).symlink_to(module)

    combined = scratch / "graphics.Module.symvers"
    external = "".join(f"0x{crc:08x}\t{symbol}\t{provider}\tEXPORT_SYMBOL\n"
                       for symbol, (crc, provider) in required.items())
    combined.write_text(original.rstrip("\n") + "\n" + external)
    subprocess.run(["python3", MARBLE / "check-kernel-module-crcs.py", "--require-all",
                    combined, module_files], check=True)


def build_probes(target, linux_headers, bin_dir):
    libs = target / "usr/lib64"
    loader = target / "lib/ld-linux-aarch64.so.1"
    compiler = os.environ.get("CC", "cc")
    flags = [compiler, "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
             f"-L{libs}", f"-Wl,-rpath-link,{libs}", f"-Wl,-rpath-link,{target / 'lib64'}"]
    programs = (
        ("hwc2-probe", HERE / "hwc2-probe.c", ["-l:libhwc2.so.1", "-l:libgralloc.so.1"]),
        ("input-probe", HERE / "input-probe.c", []),
        ("egl-probe", MARBLE / "egl/egl-init-probe.c",
         [f"-I{linux_headers}", "-DMARBLE_EGL_GATE=\"marble_halium_egl\"", "-l:libEGL.so.1"]),
    )
    for name, source, options in programs:
        output = bin_dir / name
        subprocess.run([*flags, source, *options, "-o", output], check=True)
        result = subprocess.check_output(
            [loader, "--library-path", f"{libs}:{target / 'lib64'}:{target / 'lib'}", "--list", output],
            text=True,
        )
        if "not found" in result:
            raise ValueError(f"unresolved target library in {name}")


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def stage(args, output):
    root = output / "root"
    bin_dir = root / "usr/libexec/marble-halium-graphics"
    assets = root / "usr/share/marble-halium/graphics"
    for directory in (bin_dir, assets):
        directory.mkdir(parents=True)

    modules = list(ordered_modules(args.module_tree))
    with tempfile.TemporaryDirectory(dir=output) as check_dir:
        check_module_crcs(modules, args.symvers, Path(check_dir))

    module_paths = [module.relative_to(args.module_tree) for module in modules]
    (assets / "modules.load").write_text("".join(f"{path}\n" for path in module_paths))
    module_root = Path("lib/modules") / KERNEL_RELEASE
    hardware = [(source, module_root / path) for source, path in zip(modules, module_paths)]
    hardware.extend((args.firmware / name, Path("lib/firmware") / name) for name in FIRMWARE_FILES)
    (assets / "hardware.sha256").write_text(
        "".join(f"{digest(source)}  /{path}\n" for source, path in hardware)
    )
    if args.include_kernel_assets:
        for source, path in hardware:
            destination = root / path
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, destination)

    build_probes(args.target_root, args.egl_headers, bin_dir)
    for name in ("prepare-v9-graphics.sh", "probe-hwc.sh"):
        shutil.copy2(HERE / name, bin_dir / name)
        (bin_dir / name).chmod(0o755)
    shutil.copy2(HERE / "lipstick-hwc2.conf", assets / "lipstick-hwc2.conf")

    (assets / "kernel-release").write_text(KERNEL_RELEASE + "\n")
    results = sorted(p for p in root.rglob("*") if p.is_file())
    (output / "SHA256SUMS").write_text(
        "".join(f"{digest(path)}  {path.relative_to(output)}\n" for path in results)
    )
    profile = "standalone" if args.include_kernel_assets else "existing-v9-assets"
    print(f"marble_halium_graphics_stage=ready|release={KERNEL_RELEASE}|modules={len(modules)}|profile={profile}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("module_tree", "symvers", "firmware", "target_root", "egl_headers", "output"):
        parser.add_argument(name, type=lambda path: Path(path).resolve())
    parser.add_argument("--include-kernel-assets", action="store_true",
                        help="include verified module and firmware files in the overlay")
    args = parser.parse_args()
    if args.output.exists():
        parser.error("choose a new overlay output directory")
    with tempfile.TemporaryDirectory(prefix=".marble-graphics-", dir=args.output.parent) as temp:
        output = Path(temp) / "overlay"
        stage(args, output)
        output.rename(args.output)


if __name__ == "__main__":
    main()
