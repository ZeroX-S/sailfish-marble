#!/usr/bin/env python3
"""Compare each module import with the target's kernel and provider exports."""

import argparse
from pathlib import Path
import subprocess


def command(*args):
    return subprocess.check_output(args, text=True)


def symvers(path):
    symbols = {}
    for line in path.read_text().splitlines():
        crc, name, owner, *_ = line.split()
        entry = (int(crc, 16), owner)
        if name in symbols and symbols[name] != entry:
            raise ValueError(f"conflicting entries for {name} in {path}")
        symbols[name] = entry
    return symbols


def nm(path, *options):
    return (line.split() for line in command("nm", *options, str(path)).splitlines())


def module_key(path):
    return Path(path).name.removesuffix(".ko").replace("-", "_")


def vermagic(path):
    return command("modinfo", "-F", "vermagic", str(path)).strip()


def inspect(module, symbols, providers, expected):
    if vermagic(module) != expected:
        raise ValueError(f"{module}: {vermagic(module)!r} != {expected!r}")

    versions = {}
    for line in command("modprobe", "--show-modversions", str(module)).splitlines():
        crc, name = line.split()
        versions[name] = int(crc, 16)
    if not versions:
        raise ValueError(f"{module}: missing __versions")
    undefined = {name for kind, name in nm(module, "--undefined-only") if kind == "U"}
    missing = undefined - versions.keys()
    if missing:
        raise ValueError(f"{module}: imports without CRCs: {', '.join(sorted(missing))}")

    imports_by_provider = {}
    for name, crc in sorted(versions.items()):
        if name not in symbols:
            raise ValueError(f"{module}: {name} absent from effective.symvers")
        expected_crc, owner = symbols[name]
        if crc != expected_crc:
            raise ValueError(
                f"{module}: {name}: module CRC {crc:#010x}, target CRC {expected_crc:#010x}"
            )
        if owner != "vmlinux":
            imports_by_provider.setdefault(module_key(owner), {})[name] = crc
        print(f"{module.name}\t{crc:#010x}\t{name}\t{owner}")

    for owner, imports in sorted(imports_by_provider.items()):
        candidates = [p for p in providers.rglob("*.ko") if module_key(p) == owner]
        if len(candidates) != 1:
            raise ValueError(f"{module}: expected one {owner} provider, got {candidates}")
        provider = candidates[0]
        if vermagic(provider) != expected:
            raise ValueError(f"{provider}: {vermagic(provider)!r} != {expected!r}")
        exports = {}
        names = set()
        for fields in nm(provider, "--defined-only"):
            if len(fields) == 3:
                value, kind, name = fields
                if kind == "A" and name.startswith("__crc_"):
                    exports[name.removeprefix("__crc_")] = int(value, 16)
                if name.startswith("__ksymtab_") and kind.lower() in {"r", "d", "t"}:
                    names.add(name.removeprefix("__ksymtab_"))
        for name, crc in imports.items():
            if exports.get(name) != crc or name not in names:
                raise ValueError(f"{provider} does not export {name} at CRC {crc:#010x}")
        print(f"provider={provider}|verified_exports={len(imports)}")
    print(f"module={module.name}|vermagic={expected}|strong_imports={len(undefined)}"
          f"|versions={len(versions)}|providers={len(imports_by_provider)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("effective_symvers", type=Path)
    parser.add_argument("provider_dir", type=Path)
    parser.add_argument("reference_module", type=Path)
    parser.add_argument("release")
    parser.add_argument("modules", nargs="+", type=Path)
    args = parser.parse_args()
    expected = vermagic(args.reference_module)
    if not expected or expected.split()[0] != args.release:
        raise SystemExit(f"reference module vermagic {expected!r} differs from {args.release}")
    try:
        symbols = symvers(args.effective_symvers)
        for module in args.modules:
            inspect(module, symbols, args.provider_dir, expected)
    except (ValueError, subprocess.CalledProcessError) as exc:
        raise SystemExit(str(exc)) from exc


if __name__ == "__main__":
    main()
