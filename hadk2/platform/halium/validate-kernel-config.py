#!/usr/bin/env python3
"""Check the resolved Marble kernel config before trying a Halium boot."""

import argparse
import gzip
import re
import sys
import zlib
from pathlib import Path


CONFIG_NAME = r"CONFIG_[A-Z0-9_]+"
ENABLED = re.compile(rf"({CONFIG_NAME})=(.+)")
DISABLED = re.compile(rf"# ({CONFIG_NAME}) is not set")
START = b"IKCFG_ST"
END = b"IKCFG_ED"

# Required by the arm64 boot and vendor mounting, LXC, or Binder paths.
BUILT_INS = (
    "ARM64",
    "BLK_DEV_INITRD",
    "BLK_DEV_LOOP",
    "BLK_DEV_DM",
    "DEVTMPFS",
    "FHANDLE",
    "TMPFS",
    "OVERLAY_FS",
    "NAMESPACES",
    "UTS_NS",
    "IPC_NS",
    "NET_NS",
    "SYSVIPC",
    "CGROUPS",
    "SECCOMP_FILTER",
    "ANDROID_BINDER_IPC",
    "ANDROID_BINDERFS",
    "MODULES",
    "MODVERSIONS",
)
BINDER_NODES = {"binder", "hwbinder", "vndbinder"}


def read_config(path):
    data = path.read_bytes()
    if data.startswith(b"\x1f\x8b"):
        data = gzip.decompress(data)
    marker = data.find(START + b"\x1f\x8b")
    if marker != -1:
        start = marker + len(START)
        end = data.index(END, start)
        data = gzip.decompress(data[start:end])
    return data.decode("utf-8")


def config_options(config_text):
    options = {}
    for line in config_text.splitlines():
        enabled = ENABLED.fullmatch(line)
        disabled = DISABLED.fullmatch(line)
        if enabled:
            name, value = enabled.groups()
        elif disabled:
            name, value = disabled.group(1), "n"
        else:
            continue
        if name in options and options[name] != value:
            raise ValueError(f"conflicting entries for {name}")
        options[name] = value
    if not options:
        raise ValueError("no Kconfig options found")
    return options


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path, help="resolved .config, config.gz, or raw kernel Image with IKCONFIG")
    parser.add_argument("--cgroup-v2", action="store_true",
                        help="validate the dedicated boot with systemd.unified_cgroup_hierarchy=1")
    args = parser.parse_args()
    try:
        options = config_options(read_config(args.config))
        fragment = Path(__file__).with_name("kernel-halium.fragment")
        expected = config_options(read_config(fragment))
    except (OSError, EOFError, ValueError, zlib.error) as error:
        print(f"{args.config}: {error}", file=sys.stderr)
        print("marble_halium_kernel_config=blocked|reason=invalid-input")
        return 1

    expected.update({f"CONFIG_{name}": "y" for name in BUILT_INS})
    if args.cgroup_v2:
        del expected["CONFIG_CGROUP_PIDS"]
        del expected["CONFIG_CGROUP_DEVICE"]
        expected.update(CONFIG_CGROUP_BPF="y", CONFIG_BPF_SYSCALL="y")
    failures = [
        f"{name}: expected {value}, found {options.get(name, 'missing')}"
        for name, value in expected.items()
        if options.get(name) != value
    ]
    binder_value = options.get("CONFIG_ANDROID_BINDER_DEVICES", '""')
    binder_nodes = set(binder_value.strip('"').split(","))
    missing_nodes = BINDER_NODES - binder_nodes
    if missing_nodes:
        failures.append(f"CONFIG_ANDROID_BINDER_DEVICES: missing {','.join(sorted(missing_nodes))}")

    if failures:
        print("\n".join(failures), file=sys.stderr)
        print(f"marble_halium_kernel_config=blocked|reason=missing-capabilities|failed={len(failures)}")
        return 1
    hierarchy = "v2" if args.cgroup_v2 else "hybrid"
    print(f"marble_halium_kernel_config=ready|checks={len(expected) + len(BINDER_NODES)}|scope=config-only"
          f"|cgroup={hierarchy}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
