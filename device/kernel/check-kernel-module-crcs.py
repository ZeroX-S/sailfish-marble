#!/usr/bin/env python3
"""Compare vendor module imports against the built kernel's exported CRCs."""

import argparse
from pathlib import Path
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("symvers", type=Path, help="vmlinux.symvers from the kernel build")
    parser.add_argument("module_dir", type=Path, help="directory containing extracted .ko files")
    parser.add_argument("--require-all", action="store_true",
                        help="fail if an import is missing from the supplied symbol table")
    args = parser.parse_args()
    modules = sorted(args.module_dir.resolve().rglob("*.ko"))
    if not modules:
        parser.error(f"No extracted .ko files under {args.module_dir}")
    symbols = {}
    for line in args.symvers.read_text().splitlines():
        if line.strip():
            crc, name, *_ = line.split()
            symbols[name] = int(crc, 16)

    kernel_imports = mismatches = external_imports = matching_modules = 0
    for module in modules:
        module_imports = module_mismatches = 0
        imported = subprocess.check_output(["modprobe", "--show-modversions", module], text=True)
        for line in imported.splitlines():
            crc, name = line.split()
            if name not in symbols:
                external_imports += 1
                continue
            kernel_imports += 1
            module_imports += 1
            if int(crc, 16) != symbols[name]:
                mismatches += 1
                module_mismatches += 1
                if mismatches <= 12:
                    print(f"crc_mismatch|module={module.name}|symbol={name}|"
                          f"module_crc={crc}|kernel_crc=0x{symbols[name]:08x}")
        if module_imports and not module_mismatches:
            matching_modules += 1

    print(f"marble_kernel_import_crcs|modules={len(modules)}|kernel_imports={kernel_imports}|"
          f"crc_mismatches={mismatches}|fully_matched_kernel_imports={matching_modules}|"
          f"imports_outside_vmlinux={external_imports}")
    return int(kernel_imports == 0 or mismatches > 0 or (args.require_all and external_imports > 0))


if __name__ == "__main__":
    raise SystemExit(main())
