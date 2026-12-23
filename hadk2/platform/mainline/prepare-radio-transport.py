#!/usr/bin/env python3
"""Add the V9 Android radio identity to a temporary Marble boot transport."""

import argparse
from functools import partial
from pathlib import Path
import shutil
import subprocess

from repack_marble_fit import get, repack


BOOTARGS = "/chosen/bootargs"
RADIO_ARGUMENTS = ("androidboot.baseband=msm", "androidboot.hardware=qcom")


def add_radio_bootargs(_work, baseline, output, fit, *, arguments):
    before = fit.fit_properties(baseline.read_bytes())
    compatible = bytes(before.get("/compatible", b"")).split(b"\0")
    if b"xiaomi,marble" not in compatible:
        raise ValueError("baseline device tree is not Marble")
    current = get(baseline, "/chosen", "bootargs")
    existing_keys = {arg.split("=", 1)[0] for arg in current.split()}
    if any(arg.split("=", 1)[0] in existing_keys for arg in arguments):
        raise ValueError("baseline already sets an Android radio boot argument")

    shutil.copyfile(baseline, output)
    updated = " ".join((current, *arguments))
    subprocess.run(["fdtput", "-t", "s", output, "/chosen", "bootargs", updated], check=True)
    after = fit.fit_properties(output.read_bytes())
    if before.keys() != after.keys() or {key for key in before if before[key] != after[key]} != {BOOTARGS}:
        raise ValueError("device tree changes must be limited to /chosen/bootargs")
    if get(output, "/chosen", "bootargs") != updated:
        raise ValueError("radio boot arguments failed readback")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("mkbootimg", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--baseband-only", action="store_true",
                        help="keep the baseline Android hardware name and its init scripts")
    args = parser.parse_args()
    output = args.output.resolve()
    try:
        arguments = RADIO_ARGUMENTS[:1] if args.baseband_only else RADIO_ARGUMENTS
        transform = partial(add_radio_bootargs, arguments=arguments)
        baseline = repack(args.baseline.resolve(), args.mkbootimg.resolve(), output, transform)
        with (output / "SOURCE").open("a") as receipt:
            receipt.write(f"baseline_sha256={baseline}\n")
            receipt.writelines(f"{arg}\n" for arg in arguments)
        print("marble_android_radio_transport=ready|fdt=bootargs-only|kernel=identical|initramfs=identical")
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        raise SystemExit(f"Marble Android radio transport: {error}") from error


if __name__ == "__main__":
    main()
