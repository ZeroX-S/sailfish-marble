#!/usr/bin/env python3
"""Enable the board's NFC bus in an already verified Marble FIT transport."""

import argparse
import hashlib
from pathlib import Path
import subprocess
import sys


HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from repack_marble_fit import get, overlay, repack

QUP = "/soc@0/geniqup@ac0000"
BUS = f"{QUP}/i2c@a84000"
PINS = "/soc@0/pinctrl@f100000"
SUPPLY = "/soc@0/rsc@17a00000/regulators-0/smps10"
SOURCE = HERE / "enable-marble-nci.dtso"


def overlay_device_tree(work, baseline, output, fit):
    if get(baseline, BUS, "status") != "disabled" or get(baseline, QUP, "status") != "disabled":
        raise ValueError("the baseline must leave the NFC bus disabled")
    if get(baseline, PINS, "compatible") != "qcom,sm8475-tlmm":
        raise ValueError("unexpected NFC GPIO controller")
    if get(baseline, SUPPLY, "regulator-name") != "pm8350_s10" or any(
            get(baseline, SUPPLY, f"regulator-{bound}-microvolt", "u") != "1800000"
            for bound in ("min", "max")):
        raise ValueError("expected the board's fixed 1.8 V NFC rail")
    before = fit.fit_properties(baseline.read_bytes())
    if any(key.startswith("/__symbols__/") for key in before):
        raise ValueError("overlay expects the stripped Marble base device tree")
    overlay(work, baseline, output, SOURCE, (("tlmm", PINS), ("vreg_s10", SUPPLY)))

    after = fit.fit_properties(output.read_bytes())
    changed = {key for key in before.keys() & after.keys() if before[key] != after[key]}
    if changed != {f"{QUP}/status", f"{BUS}/status", f"{BUS}/pinctrl-0"} or before.keys() - after.keys():
        raise ValueError(f"unexpected changes to existing FDT properties: {changed}")
    prefixes = (f"{BUS}/nfc@28/", f"{PINS}/nfc-i2c-state/", f"{PINS}/nfc-irq-state/",
                f"{PINS}/nfc-control-state/")
    if any(key != f"{BUS}/clock-frequency" and not key.startswith(prefixes)
           for key in after.keys() - before.keys()):
        raise ValueError("unexpected additional FDT properties")
    if (get(output, QUP, "status") != "okay" or get(output, BUS, "status") != "okay" or
            get(output, f"{BUS}/nfc@28", "compatible") != "xiaomi,marble-nci-halium"):
        raise ValueError("NFC bus or controller is missing")


def prepare(baseline, mkbootimg, output):
    src_sha = repack(baseline, mkbootimg, output, overlay_device_tree)
    overlay_sha = hashlib.sha256(SOURCE.read_bytes()).hexdigest()
    with (output / "SOURCE").open("a") as receipt:
        receipt.write(f"baseline_sha256={src_sha}\noverlay_sha256={overlay_sha}\n"
                      "interrupt=21,falling-edge\nnfc=i2c@a84000:0x28\n")
    print("marble_nfc_transport=ready|scope=fdt-only|kernel=identical|initramfs=identical")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("mkbootimg", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        prepare(args.baseline.resolve(), args.mkbootimg.resolve(), args.output.resolve())
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        raise SystemExit(f"Marble NFC transport: {error}") from error
