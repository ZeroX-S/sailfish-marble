#!/usr/bin/env python3
"""Prepare a verified Marble FIT and a U-Boot environment for UFS loading."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import sys
import tempfile
import zlib

from repack_marble_fit import HERE, load


DIRECTORY = "/var/lib/marble-halium-stage/5.3.0.26/boot"
V9_FILES = {
    "boot_b": "boot-b.img",
    "vendor_boot_b": "vendor-boot-b.img",
    "dtbo_b": "dtbo-b.img",
}
V9_SLOT_POLICY = "one-shot-preserve-default"
V9_BOOTCONFIG_POLICY = "vendor-owns-hardware"
# Static keys extracted from the protected Vendor Boot image below. U-Boot
# appends androidboot.* arguments, and Linux rejects redefined keys.
V9_BOOTCONFIG_VENDOR_SHA256 = "874b4e8d5c73e1db1a5726422a9084d3ee2fb8f1fc1566982f5b40b02d767bc3"
V9_VENDOR_BOOTCONFIG_KEYS = frozenset({
    "androidboot.hardware",
    "androidboot.memcg",
    "androidboot.usbcontroller",
})


def validate_v9_bootargs(environment_text, vendor_keys=V9_VENDOR_BOOTCONFIG_KEYS):
    (line,) = (line for line in environment_text.splitlines()
               if line.startswith("marble_v9_args=setenv bootargs "))
    keys = [arg.split("=", 1)[0] for arg in line.split() if arg.startswith("androidboot.")]
    if len(keys) != len(set(keys)):
        raise ValueError("V9 bootargs repeat an Android bootconfig key")
    if overlap := vendor_keys.intersection(keys):
        raise ValueError("V9 bootargs redefine Vendor Boot keys: " + ", ".join(sorted(overlap)))


def environment(fit_path, fit_sha, fit_size, userdata_uuid, v9_directory, v9, boot_v9=False,
                board_fdt=None, diagnose_v9=False):
    text = r"""bootdelay=0
bootretry=-1
stdin=serial,button-kbd
stdout=serial,vidconsole
stderr=serial,vidconsole
preboot=scsi scan
bootcmd=setenv bootcmd run marble_menu; bootmenu 5
marble_menu=bootmenu -1
button_cmd_0_name=Volume Down
button_cmd_0=run marble_menu
fastboot_bootcmd=echo Use the verified UFS boot menu
marble_find_root=part number scsi 0 userdata marble_userdata && fsuuid scsi 0:$marble_userdata marble_uuid && test "$marble_uuid" = @USERDATA_UUID@
marble_load_fit=run marble_find_root && size scsi 0:$marble_userdata @FIT_PATH@ && test "$filesize" = @FIT_SIZE@ && load scsi 0:$marble_userdata $fastboot_addr_r @FIT_PATH@ && hash sha256 $fastboot_addr_r $filesize marble_sha && test "$marble_sha" = @FIT_SHA@
marble_boot_fit=if test "$kernel_addr_r" = a76400000 && run marble_load_fit; then setenv bootargs; bootm $fastboot_addr_r; fi; echo Mainline boot failed - entering USB Fastboot; fastboot -l $fastboot_addr_r usb 0; run marble_menu
marble_v9_boot_addr=0x9001ff000
marble_v9_vendor_addr=0x910000000
marble_v9_dtbo_addr=0x918000000
marble_v9_load_boot=size scsi 0:$marble_userdata @V9_DIR@/boot-b.img && itest.l $filesize -gt 0 && itest.l $filesize -le f000000 && load scsi 0:$marble_userdata $marble_v9_boot_addr @V9_DIR@/boot-b.img && hash sha256 $marble_v9_boot_addr $filesize marble_sha && test "$marble_sha" = @V9_BOOT_SHA@
marble_v9_load_vendor=size scsi 0:$marble_userdata @V9_DIR@/vendor-boot-b.img && itest.l $filesize -gt 0 && itest.l $filesize -le 6000000 && load scsi 0:$marble_userdata $marble_v9_vendor_addr @V9_DIR@/vendor-boot-b.img && hash sha256 $marble_v9_vendor_addr $filesize marble_sha && test "$marble_sha" = @V9_VENDOR_SHA@
marble_v9_load_dtbo=size scsi 0:$marble_userdata @V9_DIR@/dtbo-b.img && itest.l $filesize -gt 0 && itest.l $filesize -le 2000000 && load scsi 0:$marble_userdata $marble_v9_dtbo_addr @V9_DIR@/dtbo-b.img && hash sha256 $marble_v9_dtbo_addr $filesize marble_sha && test "$marble_sha" = @V9_DTBO_SHA@
marble_v9_fdt=abootimg addr $marble_v9_boot_addr $marble_v9_vendor_addr && abootimg get dtb --index=0 marble_v9_dtb marble_v9_dtb_size && fdt move $marble_v9_dtb $fdt_addr_r 0x200000 && fdt addr $fdt_addr_r && adtimg addr $marble_v9_dtbo_addr && adtimg get dt --index=0 marble_v9_overlay && fdt apply $marble_v9_overlay
marble_v9_args=setenv bootargs androidboot.slot_suffix=_b androidboot.baseband=msm androidboot.boot_devices=soc/1d84000.ufshc androidboot.bootdevice=1d84000.ufshc androidboot.dtb_idx=0 androidboot.dtbo_idx=0 androidboot.verifiedbootstate=orange androidboot.vbmeta.device_state=unlocked msm_drm.dsi_display0=qcom,mdss_dsi_m16t_36_0d_0b_dsc_vid: rootwait ro init=/init
marble_boot_v9=if run marble_find_root && run marble_v9_load_boot && run marble_v9_load_vendor && run marble_v9_load_dtbo && run marble_v9_fdt && run marble_v9_args; then bootm $marble_v9_boot_addr $marble_v9_boot_addr $fdt_addr_r; fi; echo V9 boot failed - entering USB Fastboot; fastboot -l $fastboot_addr_r usb 0; run marble_menu
bootmenu_0=Sailfish OS 5.3.0.26=run marble_boot_fit
bootmenu_1=Sailfish OS V9 (slot B)=run marble_boot_v9
bootmenu_2=USB Fastboot=fastboot -l $fastboot_addr_r usb 0; run marble_menu
bootmenu_3=Reset=reset
bootmenu_4=Power off=poweroff
"""
    if board_fdt:
        original = next(row for row in text.splitlines() if row.startswith("marble_v9_fdt="))
        selected = (
            "marble_v9_fdt=abootimg addr $marble_v9_boot_addr $marble_v9_vendor_addr && "
            "size scsi 0:$marble_userdata @V9_FDT_PATH@ && test \"$filesize\" = @V9_FDT_SIZE@ && "
            "load scsi 0:$marble_userdata $fdt_addr_r @V9_FDT_PATH@ && "
            "hash sha256 $fdt_addr_r $filesize marble_sha && test \"$marble_sha\" = @V9_FDT_SHA@ && "
            "fdt addr $fdt_addr_r && fdt resize 0x10000 && "
            "fdt get value marble_v9_model / model && "
            "test \"$marble_v9_model\" = \"Marble based on Qualcomm Technologies, Inc SM7475\""
        )
        if board_fdt.get("v9_handoff_fdt") == "current-abl":
            selected = (
                "marble_v9_fdt=abootimg addr $marble_v9_boot_addr $marble_v9_vendor_addr && "
                "test -n \"$marble_fw_fdt_addr\" && fdt addr $marble_fw_fdt_addr && "
                "fdt get value marble_v9_model / model && "
                "test \"$marble_v9_model\" = \"Marble based on Qualcomm Technologies, Inc SM7475\" && "
                "fdt get size marble_v9_hyp_bytes /hypervisor compatible && "
                "itest.l $marble_v9_hyp_bytes -gt 0 && "
                "fdt move $marble_fw_fdt_addr $fdt_addr_r 0x1f0000 && "
                "fdt addr $fdt_addr_r && fdt resize 0x10000 && echo MARBLE_V9_FW_FDT_READY"
            )
        text = text.replace(original, selected)
        text = text.replace("androidboot.dtb_idx=0 androidboot.dtbo_idx=0",
                            f"androidboot.dtb_idx={board_fdt['v9_dtb_index']} androidboot.dtbo_idx={board_fdt['v9_dtbo_index']}")
        if board_fdt.get("v9_slot_policy") == V9_SLOT_POLICY:
            text = text.replace("marble_v9_args=setenv bootargs ",
                                "marble_v9_args=setenv bootargs marble.ufs_v9_chain=1 "
                                "systemd.mask=marble-boot-successful.service ")
    if (boot_v9 or diagnose_v9) and not (board_fdt and board_fdt.get("v9_slot_policy") == V9_SLOT_POLICY):
        text = text.replace("marble_v9_args=setenv bootargs ",
                            "marble_v9_args=setenv bootargs marble.ufs_v9_chain=1 ")
    if boot_v9:
        text += "bootmenu_default=1\n"
    if diagnose_v9:
        if not board_fdt:
            raise ValueError("V9 preparation diagnostics require the matched board FDT")
        firmware_diagnostic = ""
        if board_fdt.get("v9_handoff_fdt") == "current-abl":
            firmware_diagnostic = (
                "if test -n \"$marble_fw_fdt_addr\"; then echo MARBLE_ABL_CURRENT_FDT; "
                "fdt addr $marble_fw_fdt_addr; fdt print / model; "
                "fdt print /hypervisor compatible; fdt print /firmware/qcom_scm compatible; fi; "
            )
        text += (
            "marble_v9_diagnose=echo MARBLE_V9_PREP_BEGIN; bdinfo; "
            "printenv kernel_addr_r ramdisk_addr_r fdt_addr_r fastboot_addr_r; "
            + firmware_diagnostic +
            "if run marble_find_root && run marble_v9_load_boot && run marble_v9_load_vendor && "
            "run marble_v9_load_dtbo && run marble_v9_fdt && run marble_v9_args; then "
            "echo MARBLE_V9_BOARD_READY; fdt print / model; fdt print / compatible; "
            "fdt print /memory; iminfo $marble_v9_boot_addr; "
            "if bootm start $marble_v9_boot_addr $marble_v9_boot_addr $fdt_addr_r && "
            "bootm loados && bootm ramdisk && bootm fdt && bootm prep; then "
            "echo MARBLE_V9_PREP_READY; echo MARBLE_V9_NO_KERNEL_JUMP; fdt addr; "
            "fdt print /memory reg; fdt print /chosen linux,initrd-start; "
            "fdt print /chosen linux,initrd-end; fdt print /chosen bootargs; "
            "else echo MARBLE_V9_PREP_FAILED; fi; else echo MARBLE_V9_BOARD_FAILED; fi; "
            "echo MARBLE_V9_NO_KERNEL_JUMP; fastboot -l $fastboot_addr_r usb 0; run marble_menu\n"
            "bootmenu_5=V9 preparation diagnostics=run marble_v9_diagnose\n"
            "bootmenu_default=5\n"
        )
    values = {
        "FIT_PATH": fit_path,
        "FIT_SHA": fit_sha,
        "FIT_SIZE": f"{fit_size:x}",
        "USERDATA_UUID": userdata_uuid,
        "V9_DIR": v9_directory,
        "V9_BOOT_SHA": v9["boot_b"],
        "V9_VENDOR_SHA": v9["vendor_boot_b"],
        "V9_DTBO_SHA": v9["dtbo_b"],
    }
    if board_fdt:
        values.update(V9_FDT_PATH=board_fdt["v9_fdt_path"],
                      V9_FDT_SIZE=f"{int(board_fdt['v9_fdt_bytes']):x}",
                      V9_FDT_SHA=board_fdt["v9_fdt_sha256"])
    for key, value in values.items():
        text = text.replace(f"@{key}@", value)
    validate_v9_bootargs(text)
    return text


def prepare(transport, bootstrap, fingerprints, userdata_uuid, output, boot_v9=False,
            board_directory=None, diagnose_v9=False, firmware_handoff=False):
    if output.exists() or output.is_symlink():
        raise ValueError("output must be a new directory")
    if board_directory is None:
        raise ValueError("new UFS capsules require --v9-board-fdt; legacy board index 0 is not valid for Marble")
    validator = load(HERE / "run-post-usb-halium.py")
    header = validator.verified_image(transport)
    validator.checked_digest(bootstrap)
    validator.validated_fit(transport, header, bootstrap, kgsl=True, panel_0d_0b=True)
    source = validator.read_fields(bootstrap)
    if source.get("archive_source") != "sidecar" or source.get("profile") != "physical":
        raise ValueError("expected a physical UFS sidecar bootstrap")
    v9 = validator.boot_fingerprints(fingerprints.read_text())
    size = struct.unpack_from("<I", header, 8)[0]
    if not 40 <= size <= 0x7000000:
        raise ValueError("FIT exceeds the pinned U-Boot load buffer")
    with transport.open("rb") as stream:
        stream.seek(4096)
        fit = stream.read(size)
    if struct.unpack_from(">II", fit) != (0xD00DFEED, len(fit)):
        raise ValueError("expected a complete FIT payload")
    checksum = hashlib.sha256(fit).hexdigest()
    fit_path = f"{DIRECTORY}/fit-{checksum}.itb"
    v9_manifest = "".join(f"{v9[label]}  {name}\n" for label, name in V9_FILES.items())
    v9_id = hashlib.sha256(v9_manifest.encode()).hexdigest()
    v9_directory = f"{DIRECTORY}/v9-{v9_id}"
    board_fields = {}
    if board_directory:
        for name in ("v9-fdt.dtb", "v9-fdt.SOURCE.json"):
            validator.checked_digest(board_directory / name)
        board_source = json.loads((board_directory / "v9-fdt.SOURCE.json").read_text())
        board = load(HERE / "prepare-v9-board-fdt.py")
        blob = (board_directory / "v9-fdt.dtb").read_bytes()
        board.validate_board(blob)
        board_sha = hashlib.sha256(blob).hexdigest()
        if (board_source.get("format") != board.PROFILE or board_source.get("fdt_sha256") != board_sha or
                board_source.get("fdt_bytes") != len(blob) or
                any(type(board_source.get(key)) is not int or not 0 <= board_source[key] < 256
                    for key in ("base_index", "overlay_index")) or
                board_source.get("vendor_boot_b_sha256") != v9["vendor_boot_b"] or
                board_source.get("dtbo_b_sha256") != v9["dtbo_b"]):
            raise ValueError("matched V9 board FDT provenance differs")
        board_fields = {"v9_board_profile": board.PROFILE, "v9_fdt_sha256": board_sha,
                        "v9_fdt_bytes": str(len(blob)),
                        "v9_fdt_path": f"{DIRECTORY}/v9-fdt-{board_sha}.dtb",
                        "v9_dtb_index": str(board_source["base_index"]),
                        "v9_dtbo_index": str(board_source["overlay_index"]),
                        "v9_slot_policy": V9_SLOT_POLICY,
                        "v9_bootconfig_policy": V9_BOOTCONFIG_POLICY}
        if v9["vendor_boot_b"] != V9_BOOTCONFIG_VENDOR_SHA256:
            raise ValueError("V9 bootconfig policy requires the verified static Vendor Boot configuration")
        if firmware_handoff:
            board_fields["v9_handoff_fdt"] = "current-abl"
    with tempfile.TemporaryDirectory(prefix=".marble-ufs-fit-", dir=output.parent) as temporary:
        bundle = Path(temporary) / "bundle"
        bundle.mkdir()
        (bundle / "fit.itb").write_bytes(fit)
        (bundle / "bootstrap.SOURCE").write_bytes(bootstrap.read_bytes())
        (bundle / "V9-SHA256SUMS").write_text(v9_manifest)
        (bundle / "uboot.env").write_text(
            environment(fit_path, checksum, len(fit), userdata_uuid, v9_directory, v9, boot_v9,
                        board_fields, diagnose_v9)
        )
        fields = {
            "format": "marble-ufs-fit-v1",
            "fit_path": fit_path,
            "fit_sha256": checksum,
            "fit_bytes": str(len(fit)),
            "userdata_uuid": userdata_uuid,
            "sidecar_uuid": source["sidecar_uuid"],
            "v9_directory": v9_directory,
            "kernel_image_sha256": source["kernel_image_sha256"],
            "bootstrap_sha256": validator.digest(bootstrap.parent / "rootfs.cpio.gz"),
            "runtime_mode": source.get("runtime_mode", "development-watchdog"),
        }
        if boot_v9:
            fields["boot_default"] = "v9"
        if diagnose_v9:
            fields["boot_default"] = "v9-diagnostics"
        fields.update(board_fields)
        if board_fields:
            for name in ("v9-fdt.dtb", "v9-fdt.SOURCE.json"):
                (bundle / name).write_bytes((board_directory / name).read_bytes())
        (bundle / "SOURCE").write_text("".join(f"{key}={value}\n" for key, value in fields.items()))
        sums = "".join(f"{validator.digest(path)}  {path.name}\n"
                       for path in sorted(bundle.iterdir()) if path.is_file())
        (bundle / "SHA256SUMS").write_text(sums)
        bundle.rename(output)
    print(f"marble_ufs_fit_capsule=ready|bytes={len(fit)}|sha256={checksum}")


def validate(directory):
    validator = load(HERE / "run-post-usb-halium.py")
    for name in ("SOURCE", "fit.itb", "uboot.env", "V9-SHA256SUMS", "bootstrap.SOURCE"):
        validator.checked_digest(directory / name)
    fields = validator.read_fields(directory / "SOURCE")
    if fields.get("format") != "marble-ufs-fit-v1":
        raise ValueError("unexpected UFS capsule format")
    if fields.get("boot_default", "mainline") not in {"mainline", "v9", "v9-diagnostics"}:
        raise ValueError("unexpected UFS default boot target")
    if fields.get("v9_slot_policy") not in {None, V9_SLOT_POLICY}:
        raise ValueError("unexpected V9 slot marking policy")
    if "v9_slot_policy" in fields and "v9_fdt_sha256" not in fields:
        raise ValueError("V9 slot policy requires the matched board FDT")
    if fields.get("v9_handoff_fdt") not in {None, "current-abl"}:
        raise ValueError("unexpected V9 firmware handoff FDT")
    if "v9_handoff_fdt" in fields and "v9_fdt_sha256" not in fields:
        raise ValueError("V9 firmware handoff requires the matched board profile")
    if fields.get("v9_bootconfig_policy") not in {None, V9_BOOTCONFIG_POLICY}:
        raise ValueError("unexpected V9 bootconfig policy")
    if "v9_bootconfig_policy" in fields and "v9_fdt_sha256" not in fields:
        raise ValueError("V9 bootconfig policy requires the matched board profile")
    fit = (directory / "fit.itb").read_bytes()
    if not 40 <= len(fit) <= 0x7000000 or struct.unpack_from(">II", fit) != (0xD00DFEED, len(fit)):
        raise ValueError("invalid FIT header or size")
    checksum = hashlib.sha256(fit).hexdigest()
    if checksum != fields["fit_sha256"] or str(len(fit)) != fields["fit_bytes"]:
        raise ValueError("FIT and capsule metadata differ")
    if fields["fit_path"] != f"{DIRECTORY}/fit-{checksum}.itb":
        raise ValueError("unexpected staged FIT path")
    if not re.fullmatch(r"[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}", fields["userdata_uuid"]):
        raise ValueError("unexpected userdata UUID")
    v9_manifest = (directory / "V9-SHA256SUMS").read_text()
    entries = re.findall(r"^([a-f0-9]{64})  ([a-z-]+\.img)$", v9_manifest, re.M)
    if len(entries) != 3 or {name for _, name in entries} != set(V9_FILES.values()):
        raise ValueError("expected the three V9 boot image digests")
    by_name = {name: checksum for checksum, name in entries}
    v9 = {label: by_name[name] for label, name in V9_FILES.items()}
    if (fields.get("v9_bootconfig_policy") == V9_BOOTCONFIG_POLICY and
            v9["vendor_boot_b"] != V9_BOOTCONFIG_VENDOR_SHA256):
        raise ValueError("V9 bootconfig policy differs from the protected Vendor Boot")
    v9_id = hashlib.sha256(v9_manifest.encode()).hexdigest()
    if fields["v9_directory"] != f"{DIRECTORY}/v9-{v9_id}":
        raise ValueError("unexpected V9 staging directory")
    board_fields = {}
    if "v9_fdt_sha256" in fields:
        for name in ("v9-fdt.dtb", "v9-fdt.SOURCE.json"):
            validator.checked_digest(directory / name)
        board = load(HERE / "prepare-v9-board-fdt.py")
        blob = (directory / "v9-fdt.dtb").read_bytes()
        board.validate_board(blob)
        board_source = json.loads((directory / "v9-fdt.SOURCE.json").read_text())
        board_sha = hashlib.sha256(blob).hexdigest()
        if (fields.get("v9_board_profile") != board.PROFILE or
                fields["v9_fdt_sha256"] != board_sha or fields["v9_fdt_bytes"] != str(len(blob)) or
                fields["v9_fdt_path"] != f"{DIRECTORY}/v9-fdt-{board_sha}.dtb" or
                board_source.get("format") != board.PROFILE or
                any(type(board_source.get(key)) is not int or not 0 <= board_source[key] < 256
                    for key in ("base_index", "overlay_index")) or
                board_source.get("fdt_sha256") != board_sha or board_source.get("fdt_bytes") != len(blob) or
                board_source.get("vendor_boot_b_sha256") != v9["vendor_boot_b"] or
                board_source.get("dtbo_b_sha256") != v9["dtbo_b"] or
                fields["v9_dtb_index"] != str(board_source["base_index"]) or
                fields["v9_dtbo_index"] != str(board_source["overlay_index"])):
            raise ValueError("V9 board FDT metadata differs")
        board_fields = fields
    expected = environment(fields["fit_path"], checksum, len(fit), fields["userdata_uuid"],
                           fields["v9_directory"], v9, fields.get("boot_default") == "v9",
                           board_fields, fields.get("boot_default") == "v9-diagnostics")
    actual = (directory / "uboot.env").read_text()
    validate_v9_bootargs(actual)
    if actual != expected:
        raise ValueError("U-Boot environment differs from the verified capsule")
    bootstrap = validator.read_fields(directory / "bootstrap.SOURCE")
    if fields["sidecar_uuid"] != bootstrap.get("sidecar_uuid"):
        raise ValueError("sidecar and bootstrap metadata differ")
    if fields["kernel_image_sha256"] != bootstrap.get("kernel_image_sha256"):
        raise ValueError("kernel and bootstrap metadata differ")
    validator.validated_fit_blob(fit, bootstrap, fields["bootstrap_sha256"],
                                 kgsl=True, panel_0d_0b=True)
    return fields


def verify_loader(path, capsule):
    image = path.read_bytes()
    if (len(image) < 8192 or image[:8] != b"ANDROID!" or
            struct.unpack_from("<I", image, 40)[0] != 4):
        raise ValueError("expected an Android v4 UFS loader")
    size, ramdisk, _, header = struct.unpack_from("<4I", image, 8)
    if ramdisk or header != 1584 or not 0 < size <= len(image) - 4096:
        raise ValueError("unexpected UFS loader payload layout")
    decoder = zlib.decompressobj(31)
    binary = decoder.decompress(image[4096:4096 + size], 4 * 1024 * 1024)
    if not decoder.eof or decoder.unconsumed_tail:
        raise ValueError("UFS loader gzip does not end within its size limit")
    dtb = decoder.unused_data
    if (len(dtb) < 40 or struct.unpack_from(">II", dtb) != (0xD00DFEED, len(dtb)) or
            b"xiaomi,marble\0" not in dtb):
        raise ValueError("UFS loader board device tree differs")
    if read_source := load(HERE / "run-post-usb-halium.py").read_fields(capsule / "SOURCE"):
        if read_source.get("v9_handoff_fdt") == "current-abl" and not all(
                marker in binary for marker in (b"marble_fw_fdt_addr", b"marble_fw_fdt_bytes", b"marble_abl_fdt=preserved")):
            raise ValueError("UFS loader lacks current ABL FDT preservation")
    for row in (capsule / "uboot.env").read_text().splitlines():
        if row.encode() + b"\0" not in binary:
            raise ValueError("compiled UFS loader environment differs from its capsule")


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--check":
        try:
            fields = validate(Path(sys.argv[2]))
            print(f"marble_ufs_fit_capsule=verified|sha256={fields['fit_sha256']}")
        except (OSError, ValueError, KeyError) as error:
            raise SystemExit(f"Marble UFS capsule: {error}") from error
        raise SystemExit(0)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("transport", type=Path)
    parser.add_argument("bootstrap_source", type=Path)
    parser.add_argument("v9_fingerprints", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--userdata-uuid", required=True)
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--boot-v9", action="store_true", help="select V9 by default for the RAM fallback test")
    selection.add_argument("--diagnose-v9", action="store_true", help="prepare V9 without jumping to its kernel, then expose USB Fastboot")
    parser.add_argument("--v9-board-fdt", type=Path, help="checked prepare-v9-board-fdt.py output")
    parser.add_argument("--v9-firmware-handoff", action="store_true", help="preserve this boot's ABL additions for the downstream V9 kernel")
    args = parser.parse_args()
    if not re.fullmatch(r"[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}", args.userdata_uuid):
        parser.error("expected the verified userdata filesystem UUID")
    try:
        prepare(args.transport.resolve(), args.bootstrap_source.resolve(),
                args.v9_fingerprints.resolve(), args.userdata_uuid, args.output.resolve(), args.boot_v9,
                args.v9_board_fdt, args.diagnose_v9, args.v9_firmware_handoff)
    except (OSError, ValueError, KeyError) as error:
        raise SystemExit(f"Marble UFS capsule: {error}") from error
