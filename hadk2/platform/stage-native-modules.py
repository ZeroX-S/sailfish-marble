#!/usr/bin/env python3
"""Stage vendor kernel modules in dependency order from depmod's index."""

import argparse
from pathlib import Path
import shutil
import subprocess


def module_key(path):
    return Path(path).name.removesuffix(".zst").removesuffix(".ko").replace("-", "_")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--overlay", type=Path, help="additional Kbuild module output")
    parser.add_argument("module_tree", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("modules", nargs="+")
    args = parser.parse_args()

    modules = {}
    for row in (args.module_tree / "modules.dep").read_text().splitlines():
        path, separator, dependencies = row.partition(":")
        if separator:
            modules[module_key(path)] = args.module_tree / path, dependencies.split()
    if args.overlay:
        overlay_keys = set()
        for module in sorted(args.overlay.rglob("*.ko")):
            key = module_key(module)
            if key in overlay_keys:
                parser.error(f"duplicate overlay module {module.name}")
            overlay_keys.add(key)
            dependencies = subprocess.check_output(["modinfo", "-F", "depends", module], text=True)
            modules[key] = module, dependencies.strip().split(",") if dependencies.strip() else []
        if not overlay_keys:
            parser.error(f"no modules in overlay {args.overlay}")

    order = []
    staged = set()
    visiting = set()

    def stage(name):
        key = module_key(name)
        if key in staged:
            return
        if key in visiting:
            raise ValueError(f"module dependency cycle at {name}")
        if key not in modules:
            parser.error(f"module dependency is missing: {name}")
        visiting.add(key)
        path, dependencies = modules[key]
        for dependency in dependencies:
            stage(dependency)
        visiting.remove(key)
        destination = args.output / path.name.removesuffix(".zst")
        if path.suffix == ".zst":
            with destination.open("wb") as output:
                subprocess.run(["zstd", "-qdc", "--", path], stdout=output, check=True)
        else:
            shutil.copyfile(path, destination)
        staged.add(key)
        order.append(destination.name)

    for name in args.modules:
        stage(name)
    print("\n".join(order))


if __name__ == "__main__":
    main()
