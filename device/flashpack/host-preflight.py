#!/usr/bin/env python3
"""Validate local deployment artifacts before invoking Android platform-tools."""
# SPDX-License-Identifier: GPL-2.0-or-later
import hashlib
from pathlib import Path
import re
import stat
import sys
import zipfile

ANDROID = {"boot": b"ANDROID!", "vendor_boot": b"VNDRBOOT",
           "dtbo": b"\xd7\xb7\xab\x1e", "vbmeta": b"AVB0"}
EFS = {"modemst1", "modemst2", "fsg", "fsc", "persist"}


def check(condition, message):
    if not condition:
        raise ValueError(message)


def file_info(path):
    st = path.lstat()
    check(stat.S_ISREG(st.st_mode), f"expected a regular file at {path.name}")
    return st


def sha256(path):
    with path.open("rb") as stream:
        checksum = hashlib.sha256()
        for data in iter(lambda: stream.read(1024 * 1024), b""):
            checksum.update(data)
    return checksum.hexdigest()


def verify_sums(directory, sums, expected):
    check(file_info(sums).st_size <= 4096, "checksum manifest too large")
    actual = {}
    for line in sums.read_text(encoding="ascii").splitlines():
        match = re.fullmatch(r"([0-9a-f]{64})  ([a-zA-Z0-9][a-zA-Z0-9_.+-]*)", line)
        check(match and match[2] in expected and match[2] not in actual,
              "unexpected or duplicate checksum manifest entry")
        actual[match[2]] = match[1]
    check(actual.keys() == expected, "checksum manifest does not cover the expected filenames")
    for name, digest in actual.items():
        path = directory / name
        file_info(path)
        check(sha256(path) == digest, f"SHA-256 mismatch for {name}")


def recovery_zip(path):
    verify_sums(path.parent, Path(f"{path}.sha256"), {path.name})
    with zipfile.ZipFile(path) as archive:
        check(archive.getinfo("install.manifest").file_size <= 4096, "install manifest too large")
        manifest = archive.read("install.manifest").splitlines()
        check(manifest[:2] == [b"FORMAT_VERSION=1", b"DEVICE=marble"] and len(manifest) >= 5,
              "unsupported Marble package")
        check(manifest[3] == b"SCOPE=marble", "the host helper accepts Marble deployment packages only")
    print(f"Verified ZIP SHA-256 for {path.name}")


def android_images(directory, after):
    verify_sums(directory, directory / "SHA256SUMS", {f"{part}.img" for part in ANDROID})
    for label, magic in ANDROID.items():
        path = directory / f"{label}.img"
        with path.open("rb") as stream:
            check(stream.read(len(magic)) == magic, f"{path.name} has an unexpected header")
        print(f"{label} {file_info(path).st_size}")
    if after:
        limits = after.read_text(encoding="ascii").splitlines()
        sizes = {}
        for row in limits:
            label, size = row.split()
            check(label in ANDROID and label not in sizes and re.fullmatch(r"0x[0-9a-fA-F]+|[0-9]+", size),
                  "unexpected fastboot partition size")
            sizes[label] = int(size, 16 if size.startswith("0x") else 10)
        check(sizes.keys() == ANDROID.keys(), "missing fastboot partition sizes")
        for label, limit in sizes.items():
            check((directory / f"{label}.img").stat().st_size <= limit, f"{label} image exceeds partition")


def efs(directory):
    check(directory.is_dir() and not directory.is_symlink(), "invalid EFS directory")
    check({p.name for p in directory.iterdir()} == EFS | {"COMPLETE", "SHA256SUMS"},
          "unexpected EFS backup inventory")
    check(file_info(directory / "COMPLETE").st_size == 0, "EFS completion record malformed")
    verify_sums(directory, directory / "SHA256SUMS", EFS)
    directory.chmod(0o700)
    for name in EFS | {"COMPLETE", "SHA256SUMS"}:
        (directory / name).chmod(0o400)


def recovery_image(path):
    info = file_info(path)
    check(4096 <= info.st_size <= 256 * (1 << 20), "Recovery image size outside expected bounds")
    with path.open("rb") as stream:
        check(stream.read(8) == b"ANDROID!", "expected an Android Recovery boot image")
    print(f"Recovery image SHA-256 {sha256(path)}")


def main():
    command, path, *extra = sys.argv[1:]
    path = Path(path)
    if command == "zip" and not extra:
        recovery_zip(path)
    elif command == "recovery" and not extra:
        recovery_image(path)
    elif command == "efs" and not extra:
        efs(path)
    elif command == "android" and len(extra) <= 1:
        android_images(path, Path(extra[0]) if extra else None)
    else:
        raise ValueError("unknown preflight command")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, zipfile.BadZipFile) as exc:
        sys.exit(f"Preflight failed: {exc}")
