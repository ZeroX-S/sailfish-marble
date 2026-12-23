#!/usr/bin/env python3
"""Stage one checked UFS FIT and copies of the installed V9 boot images."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import tempfile


BASE = Path("/var/lib/marble-halium-stage/5.3.0.26")
FILES = ("SOURCE", "fit.itb", "uboot.env", "V9-SHA256SUMS", "bootstrap.SOURCE")
BOARD_FILES = ("v9-fdt.dtb", "v9-fdt.SOURCE.json")
V9 = {"boot-b.img": ("boot_b", 0xF000000),
      "vendor-boot-b.img": ("vendor_boot_b", 0x6000000),
      "dtbo-b.img": ("dtbo_b", 0x2000000)}
UUID = r"[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}"


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def command(*args):
    return subprocess.check_output(args, text=True, timeout=20).strip()


def digest(path):
    checksum = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            checksum.update(block)
    return checksum.hexdigest()


def regular(path, size=None):
    info = path.lstat()
    require(stat.S_ISREG(info.st_mode) and (size is None or info.st_size == size),
            f"unexpected regular file: {path.name}")


def fields(path):
    result = {}
    for row in path.read_text().splitlines():
        key, value = row.split("=", 1)
        require(key not in result, "duplicate metadata field")
        result[key] = value
    return result


def entries(path, names):
    result = {}
    for row in path.read_text().splitlines():
        match = re.fullmatch(r"([a-f0-9]{64})  ([A-Za-z0-9_.-]+)", row)
        require(match is not None and match[2] not in result, "invalid checksum manifest")
        result[match[2]] = match[1]
    require(set(result) == set(names), "unexpected checksum manifest entries")
    return result


def checked_capsule(directory, expected):
    regular(directory / "SHA256SUMS")
    require(digest(directory / "SHA256SUMS") == expected, "capsule manifest checksum")
    regular(directory / "SOURCE")
    source = fields(directory / "SOURCE")
    names = (*FILES, *BOARD_FILES) if "v9_fdt_sha256" in source else FILES
    for name, checksum in entries(directory / "SHA256SUMS", names).items():
        regular(directory / name)
        require(digest(directory / name) == checksum, f"capsule checksum: {name}")
    bootstrap = fields(directory / "bootstrap.SOURCE")
    require(source["format"] == "marble-ufs-fit-v1", "capsule format")
    for key in ("userdata_uuid", "sidecar_uuid"):
        require(re.fullmatch(UUID, source[key]) is not None, "filesystem UUID")
    require(re.fullmatch(r"[a-f0-9]{64}", source["fit_sha256"]) is not None, "FIT checksum field")
    require(source["fit_sha256"] == digest(directory / "fit.itb") and
            int(source["fit_bytes"]) == (directory / "fit.itb").stat().st_size and
            40 <= int(source["fit_bytes"]) <= 0x7000000, "FIT size or checksum")
    require(source["fit_path"] == f"{BASE}/boot/fit-{source['fit_sha256']}.itb", "FIT path")
    require(source["sidecar_uuid"] == bootstrap["sidecar_uuid"] and
            source["kernel_image_sha256"] == bootstrap["kernel_image_sha256"] and
            bootstrap["profile"] == "physical" and bootstrap["archive_source"] == "sidecar",
            "bootstrap identity")
    require(source["runtime_mode"] in {"persistent", "development-watchdog"}, "runtime mode")
    require(source["runtime_mode"] == bootstrap.get("runtime_mode", "development-watchdog"),
            "bootstrap runtime mode")
    v9 = entries(directory / "V9-SHA256SUMS", V9)
    require(source["v9_directory"] == f"{BASE}/boot/v9-{digest(directory / 'V9-SHA256SUMS')}",
            "V9 copy directory")
    if "v9_fdt_sha256" in source:
        require(source.get("v9_board_profile") == "ukee-marble-matched-v1", "V9 board profile")
        require(re.fullmatch(r"[a-f0-9]{64}", source["v9_fdt_sha256"]) is not None,
                "V9 FDT checksum field")
        require(source["v9_fdt_path"] == f"{BASE}/boot/v9-fdt-{source['v9_fdt_sha256']}.dtb",
                "V9 FDT path")
        size = int(source["v9_fdt_bytes"])
        regular(directory / "v9-fdt.dtb", size)
        require(40 <= size <= 0x1F0000 and digest(directory / "v9-fdt.dtb") == source["v9_fdt_sha256"],
                "V9 FDT data")
        board = json.loads((directory / "v9-fdt.SOURCE.json").read_text())
        require(board.get("format") == source["v9_board_profile"] and
                board.get("vendor_boot_b_sha256") == v9["vendor-boot-b.img"] and
                board.get("dtbo_b_sha256") == v9["dtbo-b.img"] and
                board.get("fdt_sha256") == source["v9_fdt_sha256"] and board.get("fdt_bytes") == size,
                "V9 FDT provenance")
    return source, bootstrap, v9


def partition(label):
    matches = []
    for path in Path("/sys/class/block").glob("*/uevent"):
        info = fields(path)
        if info.get("PARTNAME") == label:
            device = Path("/dev") / path.parent.name
            status = device.stat()
            require(stat.S_ISBLK(status.st_mode) and
                    f"{os.major(status.st_rdev)}:{os.minor(status.st_rdev)}" ==
                    (path.parent / "dev").read_text().strip(), "partition device identity")
            matches.append(device)
    require(len(matches) == 1, f"partition identity: {label}")
    return matches[0]


def device_preflight(source, bootstrap, v9, boot):
    require(os.geteuid() == 0 and os.uname().release == "5.10.245-gki-g992742f9cdcc", "V9 kernel or UID")
    release = fields(Path("/etc/sailfish-release"))
    require(release.get("ID") == "sailfishos" and release.get("VERSION_ID") == "5.3.0.22", "V9 release")
    require(Path("/proc/sys/kernel/random/boot_id").read_text().strip() == boot, "V9 boot identity")
    require(re.search(r'androidboot.slot_suffix\s*=\s*"_b"', Path("/proc/bootconfig").read_text()), "V9 slot")
    compatible = set(Path("/proc/device-tree/compatible").read_bytes().split(b"\0"))
    model = Path("/proc/device-tree/model").read_bytes().rstrip(b"\0\n")
    require({b"qcom,ukee-mtp", b"qcom,ukee", b"qcom,mtp"} <= compatible and
            model == b"Marble based on Qualcomm Technologies, Inc SM7475", "Marble vendor board")
    require(command("rpm", "-q", "--qf", "%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}",
                    "droid-config-marble") == "droid-config-marble-1.0-9.marble1.aarch64", "Marble V9 package")
    userdata = partition("userdata")
    status = userdata.stat()
    require(command("findmnt", "-nr", "-o", "MAJ:MIN,FSTYPE", "--target", str(BASE)) ==
            f"{os.major(status.st_rdev)}:{os.minor(status.st_rdev)} ext4", "userdata mount")
    require(command("blkid", "-p", "-s", "UUID", "-o", "value", str(userdata)) ==
            source["userdata_uuid"], "userdata UUID")
    image = BASE / f"sidecar-{source['sidecar_uuid']}.ext4"
    regular(image, int(bootstrap["sidecar_bytes"]))
    require(not command("losetup", "-j", str(image)), "sidecar currently in use")
    require(command("blkid", "-p", "-s", "UUID", "-o", "value", str(image)) ==
            source["sidecar_uuid"], "sidecar UUID")
    require(command("blkid", "-p", "-s", "LABEL", "-o", "value", str(image)) ==
            "marble-mainline", "sidecar label")
    devices = {}
    for name, (label, maximum) in V9.items():
        device = partition(label)
        size = int(command("blockdev", "--getsize64", str(device)))
        require(0 < size <= maximum and digest(device) == v9[name], f"original V9 image: {label}")
        devices[name] = (device, size)
    return devices


def directory(path, create):
    if create and not path.exists() and not path.is_symlink():
        path.mkdir(mode=0o700)
    info = path.lstat()
    require(stat.S_ISDIR(info.st_mode) and info.st_uid == 0 and stat.S_IMODE(info.st_mode) == 0o700
            and path.resolve() == path, f"staging directory: {path.name}")


def sync_directory(path):
    fd = os.open(path, os.O_DIRECTORY | os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def copy_verified(source, target, checksum, size):
    with target.open("xb") as destination, source.open("rb") as incoming:
        os.fchmod(destination.fileno(), 0o600)
        shutil.copyfileobj(incoming, destination, 1024 * 1024)
        destination.flush()
        os.fsync(destination.fileno())
    regular(target, size)
    require(digest(target) == checksum, f"staged file checksum: {target.name}")


def stage(capsule, source, v9, devices, check):
    target = Path(source["fit_path"])
    v9_target = Path(source["v9_directory"])
    board_target = Path(source["v9_fdt_path"]) if "v9_fdt_sha256" in source else None
    names = (*FILES, *BOARD_FILES) if board_target else FILES
    for path in (BASE.parent, BASE, BASE / "boot"):
        directory(path, not check)
    if check:
        regular(target, int(source["fit_bytes"]))
        require(digest(target) == source["fit_sha256"], "staged FIT checksum")
        if board_target:
            regular(board_target, int(source["v9_fdt_bytes"]))
            require(digest(board_target) == source["v9_fdt_sha256"], "staged V9 FDT checksum")
        directory(v9_target, False)
        for name, (_, size) in devices.items():
            regular(v9_target / name, size)
            require(digest(v9_target / name) == v9[name], f"staged V9 checksum: {name}")
        return
    required = int(source["fit_bytes"]) + sum(size for _, size in devices.values()) + 64 * 1024 * 1024
    required += int(source.get("v9_fdt_bytes", "0"))
    require(shutil.disk_usage(BASE).free >= required, "insufficient userdata space")
    with tempfile.TemporaryDirectory(prefix=".ufs-boot-", dir=BASE / "boot") as temporary:
        pending = Path(temporary)
        if v9_target.exists() or v9_target.is_symlink():
            directory(v9_target, False)
            for name, (_, size) in devices.items():
                regular(v9_target / name, size)
                require(digest(v9_target / name) == v9[name], f"existing V9 copy: {name}")
        else:
            copies = pending / "v9"
            copies.mkdir(mode=0o700)
            for name, (device, size) in devices.items():
                copy_verified(device, copies / name, v9[name], size)
            sync_directory(copies)
            copies.rename(v9_target)
        if target.exists() or target.is_symlink():
            regular(target, int(source["fit_bytes"]))
            require(digest(target) == source["fit_sha256"], "existing FIT checksum")
        else:
            incoming = pending / "fit.itb"
            copy_verified(capsule / "fit.itb", incoming, source["fit_sha256"], int(source["fit_bytes"]))
            os.link(incoming, target)
        if board_target:
            if board_target.exists() or board_target.is_symlink():
                regular(board_target, int(source["v9_fdt_bytes"]))
                require(digest(board_target) == source["v9_fdt_sha256"], "existing V9 FDT checksum")
            else:
                incoming = pending / "v9-fdt.dtb"
                copy_verified(capsule / "v9-fdt.dtb", incoming, source["v9_fdt_sha256"],
                              int(source["v9_fdt_bytes"]))
                os.link(incoming, board_target)
        metadata = BASE / "boot" / f"capsule-{digest(capsule / 'SHA256SUMS')}"
        if metadata.exists() or metadata.is_symlink():
            directory(metadata, False)
            for name in (*names, "SHA256SUMS"):
                regular(metadata / name)
                require(digest(metadata / name) == digest(capsule / name), "existing capsule metadata")
        else:
            record = pending / "capsule"
            record.mkdir(mode=0o700)
            for name in (*names, "SHA256SUMS"):
                if name == "fit.itb":
                    os.link(target, record / name)
                elif name == "v9-fdt.dtb":
                    os.link(board_target, record / name)
                else:
                    copy_verified(capsule / name, record / name, digest(capsule / name),
                                  (capsule / name).stat().st_size)
            sync_directory(record)
            record.rename(metadata)
        sync_directory(BASE / "boot")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("capsule", type=Path)
    parser.add_argument("manifest_sha256")
    parser.add_argument("boot_id")
    parser.add_argument("--check", action="store_true", help="verify staged files without writing")
    args = parser.parse_args()
    try:
        require(re.fullmatch(r"[a-f0-9]{64}", args.manifest_sha256) is not None and
                re.fullmatch(UUID, args.boot_id) is not None, "argument identity")
        capsule = args.capsule.resolve(strict=True)
        if args.check:
            require(capsule == BASE / "boot" / f"capsule-{args.manifest_sha256}", "staged capsule path")
        else:
            require(command("findmnt", "-nr", "-o", "FSTYPE", "--target", str(capsule)) == "tmpfs",
                    "capsule must be in volatile staging")
        source, bootstrap, v9 = checked_capsule(capsule, args.manifest_sha256)
        devices = device_preflight(source, bootstrap, v9, args.boot_id)
        stage(capsule, source, v9, devices, args.check)
        print("marble_ufs_boot_stage=ready|mode=" + ("read-only" if args.check else "verified-ufs-copy") +
              f"|boot_id={args.boot_id}|fit_sha256={source['fit_sha256']}|v9_images=3|runtime={source['runtime_mode']}")
    except (KeyError, OSError, ValueError, subprocess.SubprocessError) as error:
        parser.exit(1, f"marble_ufs_boot_stage=blocked|reason={error}\n")


if __name__ == "__main__":
    main()
