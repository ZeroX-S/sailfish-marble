#!/usr/bin/env python3
"""Assemble a deterministic Marble recovery installer from separately supplied images."""
# SPDX-License-Identifier: GPL-2.0-or-later
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import struct
import tarfile
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
META = "META-INF/com/google/android"
TOOLS = ("busybox", "e2fsck", "mke2fs", "tar")
FIRMWARE = ("bluetooth", "dsp", "dtbo", "modem", "vbmeta", "vendor_boot")
KERNEL = "da49d71e67f5545b70c68d5c4078e7ce674daed33c288e61209fa7f171643d67"
BOOT_V5 = "bd74df608d421e2b66c02916273d4a957acf4b30521d796e8beb17fe2ac38a4c"
BOOT_V6 = "b43e2c53d0b18c081ce46cffc3ab56409555556fd52265c3dbff995e45f2d34e"
HAL_FIELDS = {
    "FORMAT_VERSION", "FSTYPE", "DATA_BLOCK_SIZE", "HASH_BLOCK_SIZE", "DATA_BLOCKS",
    "DATA_SECTORS", "HASH_ALG", "ROOT_HASH", "SALT", "EROFS_SHA256",
    "VERITY_SHA256", "SOURCE_PROFILE",
}
HEX = re.compile(r"[0-9a-f]{64}")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    with path.open("rb") as stream:
        sha = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            sha.update(block)
        return sha.hexdigest()


def regular(path, limit=1 << 41):
    info = path.stat(follow_symlinks=False)
    require(stat.S_ISREG(info.st_mode) and 0 < info.st_size <= limit,
            f"{path} must be a nonempty regular file of at most {limit} bytes")
    return path


def validate_elf(path):
    with path.open("rb") as stream:
        hdr = stream.read(64)
        require(len(hdr) == 64 and hdr[:7] == b"\x7fELF\x02\x01\x01"
                and struct.unpack_from("<H", hdr, 18)[0] == 183,
                f"{path} is not an AArch64 ELF")
        phoff = struct.unpack_from("<Q", hdr, 32)[0]
        entsize, count = struct.unpack_from("<HH", hdr, 54)
        require(entsize == 56 and 0 < count < 128, f"{path} has invalid ELF program headers")
        stream.seek(phoff)
        programs = [stream.read(entsize) for _ in range(count)]
        require(all(len(p) == 56 and struct.unpack_from("<I", p)[0] not in (2, 3)
                    for p in programs), f"{path} is dynamically linked or malformed")


def verify_tools(directory):
    sums = {}
    for line in regular(directory / "SHA256SUMS", 2048).read_text().splitlines():
        fields = line.split("  ")
        require(len(fields) == 2 and HEX.fullmatch(fields[0]) and fields[1] not in sums,
                "bad tools SHA256SUMS")
        sums[fields[1]] = fields[0]
    require(set(sums) == set(TOOLS) | {"update-binary"}, "wrong static tool inventory")
    update = regular(directory / "update-binary", 8 << 20)
    updater_data = update.read_bytes()
    paths = {}
    for tool, sha in sums.items():
        path = regular(directory / tool, 8 << 20)
        validate_elf(path)
        require(digest(path) == sha, f"static tool digest mismatch for {tool}")
        if tool != "update-binary":
            require(sha.encode() + b"\0" in updater_data, f"bootstrap does not pin tool {tool}")
            paths[tool] = path
    return update, paths


def validate_boot(path):
    require(digest(path) in {BOOT_V5, BOOT_V6}, "boot image does not match a pinned Marble boot image")
    with path.open("rb") as stream:
        header = stream.read(4096)
        require(len(header) == 4096 and header[:8] == b"ANDROID!"
                and struct.unpack_from("<I", header, 40)[0] == 4,
                "expected a v4 Android boot image")
        kernel_size, initrd_size = struct.unpack_from("<II", header, 8)
        offset = 4096 + (kernel_size + 4095) // 4096 * 4096
        require(0 < kernel_size <= 64 << 20 and 0 < initrd_size <= 64 << 20
                and offset + initrd_size <= path.stat().st_size, "malformed boot image sections")
        require(hashlib.sha256(stream.read(kernel_size)).hexdigest() == KERNEL,
                "boot image does not contain the pinned Marble GKI kernel")
        stream.seek(offset)
        require(stream.read(4) == b"\x02\x21\x4c\x18", "unsupported boot ramdisk encoding")


def validate_rootfs(path):
    with path.open("rb") as stream:
        require(stream.read(4) == b"\x28\xb5\x2f\xfd", "expected a Zstandard tarball")
    with subprocess.Popen(["zstd", "-d", "-q", "-c", "--", str(path)],
                          stdout=subprocess.PIPE) as zstd:
        try:
            seen = set()
            with tarfile.open(fileobj=zstd.stdout, mode="r|") as archive:
                for entry in archive:
                    name = Path(entry.name)
                    require(not name.is_absolute() and ".." not in name.parts,
                            f"unsafe rootfs path {entry.name!r}")
                    require(entry.isfile() or entry.isdir() or entry.issym() or entry.islnk(),
                            f"unsupported rootfs node {entry.name!r}")
                    require(str(name) not in seen, f"duplicate rootfs path {name}")
                    seen.add(str(name))
                    if entry.islnk():
                        target = Path(entry.linkname)
                        require(not target.is_absolute() and ".." not in target.parts,
                                f"unsafe hardlink {entry.name!r}")
                    if name == Path("etc/sailfish-release"):
                        require(entry.isfile() and entry.size <= 4096, "invalid Sailfish release file")
                        release = archive.extractfile(entry).read().splitlines()
                        require(b"ID=sailfishos" in release and b"VERSION_ID=5.3.0.22" in release,
                                "rootfs does not identify itself as Sailfish OS 5.3.0.22")
            required = {"etc/sailfish-release", "dev", "proc", "sys", "run",
                        "usr/lib/systemd/systemd", "usr/local/libexec/run-as-sailfish"}
            require(required <= seen and ({"bin/sh", "usr/bin/sh"} & seen),
                    "rootfs is missing the v5 handoff files or mountpoints")
            ecm = {"usr/local/libexec/marble-usb-ecm-setup",
                   "etc/systemd/system/sysinit.target.wants/marble-usb-ecm.service"}
            require("usr/sbin/usb-moded" in seen or ecm <= seen, "rootfs is missing USB startup support")
            for name in seen:
                require(name != ".marble-userdata-incomplete" and
                        not name.startswith("var/lib/marble-efs-approved-backup"),
                        f"rootfs contains installer-owned path {name}")
            while zstd.stdout.read(1024 * 1024):
                pass
            require(zstd.wait() == 0, "Zstandard verification failed")
        except Exception:
            if zstd.poll() is None:
                zstd.kill()
            raise


def verify_hal(directory, profile):
    data = regular(directory / "marble-hal.erofs")
    verity = regular(directory / "marble-hal.verity")
    manifest = regular(directory / "marble-hal.manifest", 4096)
    fields = {}
    for line in manifest.read_text(encoding="ascii").splitlines():
        key, separator, value = line.partition("=")
        require(separator and key in HAL_FIELDS and key not in fields, "invalid HAL manifest field")
        fields[key] = value
    require(fields.keys() == HAL_FIELDS, "incomplete HAL manifest")
    fixed = {"FORMAT_VERSION": "1", "FSTYPE": "erofs", "DATA_BLOCK_SIZE": "4096",
             "HASH_BLOCK_SIZE": "4096", "HASH_ALG": "sha256", "SOURCE_PROFILE": profile}
    require(all(fields[key] == value for key, value in fixed.items()), "HAL profile mismatch")
    require(all(HEX.fullmatch(fields[key]) for key in ("ROOT_HASH", "SALT", "EROFS_SHA256",
                                                         "VERITY_SHA256")), "invalid HAL hashes")
    block_size = 4096
    blocks = data.stat().st_size // block_size
    require(data.stat().st_size == blocks * block_size and blocks > 1
            and fields["DATA_BLOCKS"] == str(blocks) and fields["DATA_SECTORS"] == str(blocks * 8),
            "HAL geometry mismatch")
    with data.open("rb") as stream:
        stream.seek(1024)
        require(stream.read(4) == b"\xe2\xe1\xf5\xe0", "expected an EROFS image")
    salt = bytes.fromhex(fields["SALT"])
    # dm-verity format 1 stores the root level at offset zero and salts before each block.
    level_counts = []
    count = blocks
    while count > 1:
        count = (count + 127) // 128
        level_counts.append(count)
    require(sum(level_counts) * block_size == verity.stat().st_size, "HAL hash tree geometry mismatch")
    with data.open("rb") as image, verity.open("rb") as tree:
        parent = None
        offset = sum(level_counts) * block_size
        for count in level_counts:
            offset -= count * block_size
            tree.seek(offset)
            next_level = []
            pending = bytearray()
            inputs = parent if parent is not None else iter(lambda: image.read(block_size), b"")
            for block in inputs:
                pending.extend(block if parent is not None else hashlib.sha256(salt + block).digest())
                if len(pending) == block_size:
                    require(pending == tree.read(block_size), "HAL verity hash block mismatch")
                    next_level.append(hashlib.sha256(salt + pending).digest())
                    pending.clear()
            if pending:
                padded = pending.ljust(block_size, b"\0")
                require(padded == tree.read(block_size), "HAL verity padding or digest mismatch")
                next_level.append(hashlib.sha256(salt + padded).digest())
            require(len(next_level) == count, "HAL hash tree is incomplete")
            parent = next_level
        require(parent[0].hex() == fields["ROOT_HASH"], "HAL verity root mismatch")
    require(digest(data) == fields["EROFS_SHA256"] and digest(verity) == fields["VERITY_SHA256"],
            "HAL image digest mismatch")
    return {path.name: path for path in (data, verity, manifest)}


def firmware_images(directory, contract, fixture):
    if directory is None:
        return {}
    entries = list(directory.iterdir())
    require(entries, "optional firmware directory is empty")
    images = {}
    for path in sorted(entries):
        require(path.name in {f"{part}.img" for part in FIRMWARE},
                f"unexpected firmware member {path.name!r}")
        regular(path, 512 << 20)
        if not fixture:
            known = contract["firmware"]["ota_images"][path.stem]
            require(path.stat().st_size == known["size"] and digest(path) == known["sha256"],
                    f"{path.name} does not match the Stage 1A firmware contract")
        images[path.stem] = path
    return images


def efs_script():
    path = REPO / "device/peripherals/modem/efs-shadow"
    data = path.read_bytes()
    require(b"MARBLE_RECOVERY_BIN" in data and b"recovery-enroll) recovery_enroll" in data,
            "unexpected Recovery EFS enrollment source")
    return data


def make_archive(args):
    contract = json.loads((REPO / "device/hal-bridge/standalone/firmware-contract.json").read_text())
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,63}", args.version), "invalid version")
    require(args.out.suffix == ".zip", "output name must end in .zip")
    require(args.out.name.isascii() and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+-]*", args.out.name),
            "use a portable output ZIP basename")
    updater, tools = verify_tools(args.tools_dir)
    validate_boot(regular(args.boot_img, 128 << 20))
    validate_rootfs(regular(args.rootfs))
    hal = verify_hal(args.hal_dir, contract["source_profile"])
    firmware = firmware_images(args.firmware_dir, contract, args.qemu_fixture)
    scope = "hvf-fixture" if args.qemu_fixture else "marble"
    manifest = f"FORMAT_VERSION=1\nDEVICE=marble\nVERSION={args.version}\nSCOPE={scope}\n"
    manifest += "".join(f"FLASH={part}\n" for part in (*firmware, "boot"))
    payload = {**tools, **hal, "efs-shadow": efs_script(), "install.manifest": manifest.encode(),
               "rootfs.tar.zst": args.rootfs, "boot.img": args.boot_img,
               **{f"{part}.img": path for part, path in firmware.items()}}
    meta = {f"{META}/update-binary": updater,
            f"{META}/updater-script": b"# Installation is performed by the Marble update-binary.\n"}
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".recovery-zip-", dir=args.out.parent) as tmp:
        staging = Path(tmp)
        packed = staging / args.out.name
        checks = {}
        with zipfile.ZipFile(packed, "w", compression=zipfile.ZIP_STORED) as archive:
            for name, source in sorted((meta | payload).items()):
                length = len(source) if isinstance(source, bytes) else source.stat().st_size
                entry = zipfile.ZipInfo(name)
                entry.create_system = 3
                executable = name in TOOLS or name == f"{META}/update-binary"
                entry.external_attr = (stat.S_IFREG | (0o755 if executable else 0o644)) << 16
                # With ZIP_STORED the source length is exact. Leaving the size
                # unset avoids zipfile's speculative 5% ZIP64 headroom. The
                # writer records the actual size when it closes the entry.
                sha = hashlib.sha256()
                with archive.open(entry, "w", force_zip64=length >= zipfile.ZIP64_LIMIT) as target:
                    with (io.BytesIO(source) if isinstance(source, bytes) else source.open("rb")) as body:
                        for block in iter(lambda: body.read(1024 * 1024), b""):
                            target.write(block)
                            sha.update(block)
                if name in payload:
                    checks[name] = {"sha256": sha.hexdigest(), "bytes": length}
            sums = zipfile.ZipInfo("SHA256SUMS")
            sums.create_system = 3
            sums.external_attr = (stat.S_IFREG | 0o644) << 16
            archive.writestr(sums, "".join(f"{v['sha256']}  {k}\n" for k, v in checks.items()))
        checksum = digest(packed)
        sidecar = staging / f"{packed.name}.sha256"
        sidecar.write_text(f"{checksum}  {packed.name}\n", encoding="ascii")
        release = staging / "release-manifest.json"
        release.write_text(json.dumps({
            "device": "marble", "version": args.version, "scope": scope,
            "source_profile": contract["source_profile"], "boot_kernel_sha256": KERNEL,
            "qualified_physical_release": contract["release_flash_authorized"],
            "zip": {"name": packed.name, "sha256": checksum, "bytes": packed.stat().st_size},
            "flash_order": [*firmware, "boot"], "payload": checks,
        }, indent=2, sort_keys=True) + "\n", encoding="ascii")
        for file in (release, sidecar, packed):
            os.replace(file, args.out.parent / file.name)
    print(args.out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ("rootfs", "hal-dir", "boot-img", "tools-dir", "out"):
        parser.add_argument(f"--{option}", type=Path, required=True)
    parser.add_argument("--firmware-dir", type=Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--qemu-fixture", action="store_true",
                        help="build a fixture accepted only with the synthetic QEMU DT marker")
    args = parser.parse_args()
    try:
        # ZIP offsets use unsigned 32-bit fields. Python switches to ZIP64
        # at 2 GiB by default, which the recovery fixture's unzip can't read.
        # Reserve the all-ones ZIP64 sentinel and keep compatible ZIP records
        # throughout the rest of the classic range.
        zipfile.ZIP64_LIMIT = 0xFFFFFFFE
        make_archive(args)
    except (ValueError, OSError, tarfile.TarError) as exc:
        parser.exit(1, f"assemble-recovery-zip: {exc}\n")


if __name__ == "__main__":
    main()
