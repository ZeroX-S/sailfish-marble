#!/usr/bin/env python3
"""Hand Marble's Bluetooth UART to the Android HAL in the verified NFC profile."""

import argparse
import hashlib
from pathlib import Path
import subprocess
import sys


HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from repack_marble_fit import get, overlay, repack

UART = "/soc@0/geniqup@8c0000/serial@894000"
CLIENT = f"{UART}/bluetooth"
POWER = "/marble-bluetooth-power"
PINS = "/soc@0/pinctrl@f100000"
AON = "/wcn6855-pmu/regulators/ldo1"
NFC = "/soc@0/geniqup@ac0000/i2c@a84000/nfc@28"
SOURCE = HERE / "enable-marble-halium-bt.dtso"


def overlay_device_tree(work, baseline, output, fit):
    if (get(baseline, UART, "compatible") != "qcom,geni-uart" or
            get(baseline, UART, "status") != "okay" or
            get(baseline, CLIENT, "compatible") != "qcom,wcn6855-bt"):
        raise ValueError("baseline lacks Marble's WCN6855 Bluetooth UART")
    if (get(baseline, "/wcn6855-pmu", "compatible") != "qcom,wcn6855-pmu" or
            get(baseline, CLIENT, "vddaon-supply", "x") != get(baseline, AON, "phandle", "x")):
        raise ValueError("unexpected Bluetooth power sequencer")
    if get(baseline, NFC, "compatible") != "xiaomi,marble-nci-halium":
        raise ValueError("expected the verified Marble NFC profile")
    before = fit.fit_properties(baseline.read_bytes())
    if any(key.startswith(("/__symbols__/", f"{POWER}/")) for key in before) or f"{CLIENT}/status" in before:
        raise ValueError("unexpected baseline symbols or Bluetooth overrides")
    overlay(work, baseline, output, SOURCE, (("tlmm", PINS), ("wcn_aon", AON)))
    after = fit.fit_properties(output.read_bytes())
    if any(before[key] != after.get(key) for key in before):
        raise ValueError("Bluetooth overlay changed an unrelated base property")
    added = {f"{CLIENT}/status", f"{UART}/xiaomi,bt-uart-explicit-rts",
             f"{POWER}/compatible", f"{POWER}/vddaon-supply", f"{POWER}/swctrl-gpios"}
    if after.keys() - before.keys() != added or get(output, CLIENT, "status") != "disabled":
        raise ValueError("Bluetooth overlay did not assign exactly one power consumer and reserve the UART")
    if get(output, POWER, "vddaon-supply", "x") != get(output, AON, "phandle", "x"):
        raise ValueError("Bluetooth power consumer does not reference the WCN6855 AON rail")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("mkbootimg", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--clock-fixed-image", type=Path)
    args = parser.parse_args()
    try:
        output = args.output.resolve()
        baseline = repack(args.baseline.resolve(), args.mkbootimg.resolve(), output,
                          overlay_device_tree, args.clock_fixed_image)
        sha = hashlib.sha256(SOURCE.read_bytes()).hexdigest()
        with (output / "SOURCE").open("a") as receipt:
            receipt.write(f"baseline_sha256={baseline}\noverlay_sha256={sha}\n"
                          "interrupt=21,falling-edge\nnfc=i2c@a84000:0x28\nbluetooth=serial@894000:qca6490\n")
            if args.clock_fixed_image is not None:
                kernel_sha = hashlib.sha256(args.clock_fixed_image.read_bytes()).hexdigest()
                receipt.write(f"kernel_sha256={kernel_sha}\nuart_clock=102400000\nuart_rts=explicit\n")
        scope = "fdt-only|kernel=identical" if args.clock_fixed_image is None else "fdt-and-kernel"
        print(f"marble_bluetooth_transport=ready|scope={scope}|initramfs=identical")
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        raise SystemExit(f"Marble Bluetooth transport: {error}") from error
