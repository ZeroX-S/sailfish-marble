#!/usr/bin/env python3
"""Prepare a camera-capable RAM boot using the verified Marble board settings."""

import argparse
from pathlib import Path
import subprocess

from repack_marble_fit import HERE, get, load, repack


CAMERA_NODES = (
    "/soc@0/clock-controller@ade0000",
    "/soc@0/isp@acb6000",
    "/soc@0/cci@ac15000",
    "/soc@0/cci@ac15000/i2c-bus@0/camera@1a",
    "/soc@0/geniqup@9c0000/i2c@994000/pmic@c",
    "/soc@0/rsc@17a00000/regulators-4",
    "/soc@0/phy@ace4000",
)
SECONDARY_CCI = "/soc@0/cci@ac16000"


def prepare_camera_transport(kernel, baseline, mkbootimg, output, enable_imx355=False, bootstrap=None):
    subprocess.run(["shasum", "-a", "256", "-c", "SHA256SUMS"], cwd=kernel,
                   stdout=subprocess.DEVNULL, check=True)
    image = kernel / "Image"
    source_dtb = kernel / "sm8475-xiaomi-marble.dtb"
    fit = load(HERE / "build-fit-ram-boot.py")
    ramdisk = None
    if bootstrap is not None:
        subprocess.run(["shasum", "-a", "256", "-c", "SHA256SUMS"], cwd=bootstrap,
                       stdout=subprocess.DEVNULL, check=True)
        source = (bootstrap / "SOURCE").read_text().splitlines()
        if f"kernel_image_sha256={fit.digest(image)}" not in source:
            raise ValueError("bootstrap was built for a different kernel Image")
        ramdisk = bootstrap / "rootfs.cpio.gz"
        if f"{fit.digest(ramdisk)}  rootfs.cpio.gz" not in (bootstrap / "SHA256SUMS").read_text().splitlines():
            raise ValueError("bootstrap archive is missing from its manifest")
    nfc = load(HERE / "nfc" / "prepare-nfc-transport.py")
    bluetooth = load(HERE / "bluetooth" / "prepare-bt-transport.py")

    def apply_board_settings(work, previous, result, fit):
        bootargs = get(previous, "/chosen", "bootargs")
        if bootargs.split().count("androidboot.baseband=msm") != 1:
            raise ValueError("expected the verified Marble baseband boot argument")
        fit.verify_rtc_read_at_boot(previous.read_bytes())
        camera = work / "camera-base.dtb"
        subprocess.run(["bash", HERE / "kgsl-7.2.8" / "prepare-dtb.sh", source_dtb, camera], check=True)
        fit.prepare_panel_0b_device_tree(camera)
        tree = bytearray(camera.read_bytes())
        fit.select_goodix_falling_edge(tree)
        camera.write_bytes(tree)
        if get(camera, fit.RTC_NODE, "compatible") != "qcom,pmk8350-rtc":
            raise ValueError("camera device tree lacks the Marble PMK8350 RTC")
        rtc_props = fit.fit_properties(camera.read_bytes())
        for property_name in ("allow-set-time", "nvmem-cells", "nvmem-cell-names", "qcom,uefi-rtc-info"):
            if f"{fit.RTC_NODE}/{property_name}" in rtc_props:
                subprocess.run(["fdtput", "-d", camera, fit.RTC_NODE, property_name], check=True)
        subprocess.run(["fdtput", "-t", "s", camera, fit.RTC_NODE, "status", "okay"], check=True)
        subprocess.run(["fdtput", "-t", "s", camera, "/chosen", "bootargs", bootargs], check=True)
        with_nfc = work / "camera-nfc.dtb"
        nfc.overlay_device_tree(work, camera, with_nfc, fit)
        bluetooth_tree = work / "camera-bt.dtb" if enable_imx355 else result
        bluetooth.overlay_device_tree(work, with_nfc, bluetooth_tree, fit)
        for path in (*CAMERA_NODES, SECONDARY_CCI):
            if get(bluetooth_tree, path, "status") != "disabled":
                raise ValueError(f"camera device must start disabled: {path}")
        if enable_imx355:
            overlay = work / "imx355.dtbo"
            subprocess.run(["dtc", "-@", "-I", "dts", "-O", "dtb", "-o", overlay,
                            HERE / "camera-id-probe" / "enable-imx355-media.dtso"], check=True)
            subprocess.run(["fdtoverlay", "-i", bluetooth_tree, "-o", result, overlay], check=True)
            for path in CAMERA_NODES:
                if get(result, path, "status") != "okay":
                    raise ValueError(f"IMX355 runtime device is disabled: {path}")
            if get(result, SECONDARY_CCI, "status") != "disabled":
                raise ValueError("unrelated camera controller must remain disabled")
            subprocess.run(["fdtput", "-t", "s", result, "/chosen", "marble,halium-camera", "imx355"],
                           check=True)

    receipt = repack(baseline, mkbootimg, output, apply_board_settings, image, ramdisk)
    camera_hardware = "imx355" if enable_imx355 else "disabled"
    with (output / "SOURCE").open("a") as source:
        source.write(
            f"baseline_sha256={receipt}\n"
            f"kernel_sha256={fit.digest(image)}\n"
            f"kernel_dtb_sha256={fit.digest(source_dtb)}\n"
            "interrupt=21,falling-edge\nnfc=i2c@a84000:0x28\n"
            "bluetooth=serial@894000:qca6490\nandroidboot.baseband=msm\n"
            f"camera_hardware={camera_hardware}\n"
        )
        if ramdisk is not None:
            source.write(f"bootstrap_sha256={fit.digest(ramdisk)}\n")
    print(f"marble_camera_transport=ready|camera_hardware={camera_hardware}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kernel", type=Path)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("mkbootimg", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--enable-imx355", action="store_true")
    parser.add_argument("--bootstrap", type=Path)
    args = parser.parse_args()
    try:
        prepare_camera_transport(args.kernel.resolve(), args.baseline.resolve(),
                                 args.mkbootimg.resolve(), args.output.resolve(), args.enable_imx355,
                                 args.bootstrap.resolve() if args.bootstrap is not None else None)
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        raise SystemExit(f"Marble camera transport: {error}") from error
