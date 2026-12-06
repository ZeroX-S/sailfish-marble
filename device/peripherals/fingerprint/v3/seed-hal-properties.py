"""Seed the slot-B private fingerprint property area for Android userspace."""
import argparse
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "v2"))
from properties import build, load_properties


def read_properties(path):
    return dict(line.split("=", 1) for line in path.read_text().splitlines()
                if line and not line.startswith("#") and "=" in line)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("vendor_build_prop", type=Path)
    parser.add_argument("system_build_prop", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--qemu-listeners-ready", action="store_true")
    args = parser.parse_args()
    vendor = read_properties(args.vendor_build_prop)
    system = read_properties(args.system_build_prop)
    properties = load_properties(args.vendor_build_prop)
    # The Milan finger-down path calls perf_hint through a pointer initialized
    # from this property. The pinned library handles an absent Perf HAL.
    properties["ro.vendor.extension_library"] = vendor["ro.vendor.extension_library"]
    for source, keys in (
        (system, ("ro.build.version.release", "ro.build.version.sdk",
                  "ro.build.version.sdk_minor", "ro.build.version.codename",
                  "ro.build.version.security_patch")),
        (vendor, ("ro.vendor.build.version.release", "ro.vendor.build.version.sdk",
                  "ro.vendor.build.version.sdk_minor", "ro.vendor.build.security_patch",
                  "ro.hardware.keystore_desede", "vendor.gatekeeper.disable_spu",
                  "ro.product.first_api_level", "ro.board.first_api_level", "ro.board.api_level")),
    ):
        properties.update({key: source[key] for key in keys})
    if args.qemu_listeners_ready:
        properties["vendor.sys.listeners.registered"] = "true"
    args.output.write_bytes(build(properties.items()))


if __name__ == "__main__":
    main()
