#!/usr/bin/env python3
"""Verify the Marble recovery engine on the pinned kernel with Apple HVF."""
# SPDX-License-Identifier: GPL-2.0-or-later
import argparse
from copy import copy
from concurrent.futures import ThreadPoolExecutor
from dataclasses import replace
import gzip
import hashlib
import json
from pathlib import Path
import platform
import runpy
import shlex
import shutil
import stat
import struct
import subprocess
import tempfile
import zipfile

VERIFY = Path(__file__).resolve().parent
FLASH = VERIFY.parent
REPO = FLASH.parents[1]
OUT = REPO / "work/builds/recovery-zip-engine-v1"
P7 = REPO / "work/builds/cross-device-core-v1"
REFERENCE = runpy.run_path(str(P7 / "run-hvf.py"))
Partition, gpt = REFERENCE["Partition"], REFERENCE["gpt"]
MIB, GIB, SECTOR = 1 << 20, 1 << 30, 512
BOOT = P7 / "boot-userdata-std-v5.img"
EXPECTED = REFERENCE["EXPECTED_KERNEL"]
VM = "marble-hadk"
BASE = "/var/lib/marble-hadk/build-p8-recovery-engine"
META = "META-INF/com/google/android/update-binary"
OPTIONAL = ("bluetooth", "dsp", "dtbo", "modem", "vbmeta", "vendor_boot")
NEGATIVE = {
    "wrong-device": "unsupported hardware identity",
    "conflicting-slot": "missing, invalid or conflicting slot suffix",
    "xbl": "forbidden partition xbl",
    "persist": "forbidden partition persist",
    "super": "forbidden partition super",
    "recovery": "forbidden partition recovery",
    "corrupt": "payload verification failed for rootfs.tar.zst",
    "missing-efs": "read-only EFS enrollment failed",
    "active-mss": "MSS must be offline",
}


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def capture(*args):
    return subprocess.check_output(args, text=True).strip()


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def file_sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def remote(*args, **kwargs):
    return run("limactl", "shell", VM, "--", *args, **kwargs)


def with_fixtures(stage, fixture, initial, package, build_tools):
    with tempfile.TemporaryFile() as stream:
        run("tar", "--format=ustar", "-C", str(VERIFY), "-cf", "-",
            "make-fixtures.sh", "metadata-witness.c", "boot-witness.sh", stdout=stream)
        stream.seek(0)
        remote("tar", "-C", stage, "-xf", "-", stdin=stream)
    remote("bash", f"{stage}/make-fixtures.sh", stage)
    fixture.mkdir()
    with tempfile.TemporaryFile() as stream:
        remote("tar", "-C", f"{stage}/out", "-cf", "-", ".", stdout=stream)
        stream.seek(0)
        run("tar", "-C", str(fixture), "-xf", "-", stdin=stream)
    run(str(FLASH / "assemble-recovery-zip.sh"), "--qemu-fixture", "--version", "5.3.0.22-hvf",
        "--rootfs", str(fixture / "rootfs.tar.zst"), "--hal-dir", str(fixture / "hal"),
        "--boot-img", str(BOOT), "--firmware-dir", str(fixture / "firmware"),
        "--tools-dir", str(build_tools), "--out", str(package))
    with package.open("rb") as stream:
        remote("sh", "-c", 'mkdir "$1"/data; cat > "$1"/data/sailfish.zip', "sh", stage,
               stdin=stream)
    remote("sh", "-ec",
           'truncate -s 128M "$1"/data.ext4; '
           'mkfs.ext4 -q -F -L initial-android -O ^metadata_csum_seed,^orphan_file '
           '-d "$1"/data "$1"/data.ext4', "sh", stage)
    with initial.open("wb") as stream:
        remote("cat", f"{stage}/data.ext4", stdout=stream)


def unpack_boot(path, os_image, ramdisk):
    data = path.read_bytes()
    require(data[:8] == b"ANDROID!" and struct.unpack_from("<I", data, 40)[0] == 4, "bad boot header")
    ks, rs = struct.unpack_from("<II", data, 8)
    begin = 4096 + (ks + 4095) // 4096 * 4096
    image = data[4096:4096 + ks]
    initrd = data[begin:begin + rs]
    require(sha(image) == EXPECTED and len(initrd) == rs, "wrong kernel or truncated ramdisk")
    os_image.write_bytes(image)
    ramdisk.write_bytes(initrd)
    return data[44:1580].split(b"\0")[0].decode()


def cpio(path, entries):
    with path.open("wb") as stream, gzip.GzipFile(filename="", mode="wb", fileobj=stream, mtime=0) as archive:
        position = 0
        for i, (name, (mode, data)) in enumerate((*entries.items(), ("TRAILER!!!", (0, b""))), 1):
            pathname = name.encode() + b"\0"
            header = b"070701" + b"".join(f"{v:08x}".encode() for v in
                (i, mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(pathname), 0))
            archive.write(header + pathname)
            position += len(header) + len(pathname)
            pad = -position % 4
            archive.write(bytes(pad) + data)
            position += pad + len(data)
            pad = -position % 4
            archive.write(bytes(pad))
            position += pad


def make_initrd(path, scenario, tools, fixture, package):
    entries = {name: (stat.S_IFDIR | 0o755, b"") for name in
               ("bin", "data", "dev", "fixture", "inspect", "proc", "sys", "tmp")}
    entries["bin/sh"] = (stat.S_IFLNK | 0o777, b"../fixture/busybox")
    for name, source in {
        "init": VERIFY / "recovery-init.sh", "fixture/busybox": tools / "busybox",
        "fixture/update-binary": tools / "update-binary",
        "fixture/metadata-witness": fixture / "metadata-witness",
    }.items():
        entries[name] = (stat.S_IFREG | 0o755, source.read_bytes())
    entries["fixture/scenario"] = (stat.S_IFREG | 0o644, scenario.encode())
    if scenario != "happy":
        entries["fixture/package.zip"] = (stat.S_IFREG | 0o644, package.read_bytes())
    cpio(path, entries)


def corrupt_package(source, dest, case):
    with zipfile.ZipFile(source) as original, zipfile.ZipFile(dest, "w") as changed:
        for member in original.infolist():
            data = original.read(member)
            if case == "corrupt" and member.filename == "rootfs.tar.zst":
                data = bytes([data[0] ^ 1]) + data[1:]
            elif case in ("xbl", "persist", "super", "recovery"):
                manifest = original.read("install.manifest")
                altered = manifest.replace(b"FLASH=boot\n", f"FLASH={case}\nFLASH=boot\n".encode())
                if member.filename == "install.manifest":
                    data = altered
                elif member.filename == "SHA256SUMS":
                    data = data.replace(sha(manifest).encode(), sha(altered).encode())
            changed.writestr(copy(member), data)


def sentinel(name):
    return f"Stage 3A keep unchanged {name}\n".encode()


def make_userdata(disk, userdata_fixture, capacity):
    super_part = Partition(1, 2048, 16 * MIB // SECTOR, "super", sentinel("super"))
    data_start = 64 * MIB // SECTOR
    userdata = Partition(2, data_start, capacity * GIB // SECTOR - data_start - 2048,
                         "userdata", userdata_fixture.read_bytes())
    gpt(disk, capacity * GIB, [super_part, userdata])
    return super_part, userdata


def make_disks(work, userdata_fixture):
    disk_a = work / "disk-a.raw"
    super_part, _ = make_userdata(disk_a, userdata_fixture, 128)
    cursor = 2048
    parts_e = {}
    for i, name in enumerate(("boot_a", "boot_b", "vendor_boot_a", "dtbo_a", "vbmeta_a",
                              "modem_a", "bluetooth_a", "dsp_a", "recovery_a", "xbl_a"), 1):
        size = (48 if name.startswith("boot_") else 2) * MIB // SECTOR
        parts_e[name] = Partition(i, cursor, size, name, sentinel(name))
        cursor += size
    disk_e = work / "disk-e.raw"
    gpt(disk_e, 128 * MIB, parts_e.values())
    disk_f, disk_f_missing = work / "disk-f.raw", work / "disk-f-missing.raw"
    parts_f = []
    cursor = 2048
    for i, (name, size) in enumerate((("modemst1", 8), ("modemst2", 8), ("fsg", 8),
                                      ("fsc", 1), ("persist", 32)), 1):
        payload = (P7 / "fixtures/persist.ext4").read_bytes() if name == "persist" else sentinel(name)
        parts_f.append(Partition(i, cursor, size * MIB // SECTOR, name, payload))
        cursor += size * MIB // SECTOR
    gpt(disk_f, 64 * MIB, parts_f)
    gpt(disk_f_missing, 64 * MIB,
        [replace(part, label="missing_fixture_label") if part.label == "modemst1" else part for part in parts_f])
    return (disk_a, disk_e, disk_f), disk_f_missing, super_part, parts_e


def disk_region(disk, part, length=None):
    with disk.open("rb") as stream:
        stream.seek(part.first * SECTOR)
        body = stream.read(length if length is not None else part.sectors * SECTOR)
    require(len(body) == (length if length is not None else part.sectors * SECTOR), "short partition read")
    return body


def protected_hashes(disks, super_part, parts_e):
    return {"disk_f_all": file_sha(disks[2]),
            "super": sha(disk_region(disks[0], super_part)),
            **{name: sha(disk_region(disks[1], parts_e[name]))
               for name in ("boot_b", "recovery_a", "xbl_a")}}


def qemu_args():
    return ["qemu-system-aarch64", "-machine", "virt,accel=hvf,gic-version=3", "-cpu", "host",
            "-smp", "2", "-m", "2304", "-display", "none", "-serial", "stdio", "-monitor", "none",
            "-nodefaults", "-no-reboot", "-device", "qemu-xhci,id=xhci"]


def disk_args(disks):
    args = []
    for i, path in enumerate(disks):
        fmt = "qcow2" if path.suffix == ".qcow2" else "raw"
        args += ["-drive", f"file={path},if=none,id=d{i},format={fmt},cache=writeback",
                 "-device", f"usb-storage,bus=xhci.0,drive=d{i},port={i+1}"]
    return args


def make_dt(work, kernel, initrd, disks):
    stock = work / "virt.dtb"
    run(*qemu_args(), "-machine", f"dumpdtb={stock}", "-kernel", str(kernel),
        "-initrd", str(initrd), *disk_args(disks), capture_output=True)
    good, wrong = work / "marble.dtb", work / "wrong.dtb"
    for path, compat in ((good, ("xiaomi,marble", "qcom,ukee-mtp", "openai,marble-hvf-fixture", "linux,dummy-virt")),
                         (wrong, ("unrelated,test-board", "openai,marble-hvf-fixture", "linux,dummy-virt"))):
        shutil.copyfile(stock, path)
        run("fdtput", "-t", "s", str(path), "/", "compatible", *compat)
        run("fdtput", "-t", "s", str(path), "/", "model",
            "Marble based on Qualcomm Technologies, Inc SM7475")
    return good, wrong


def boot(case, kernel, initrd, disks, dt, cmdline, logs):
    args = [*qemu_args(), "-kernel", str(kernel), "-initrd", str(initrd),
            "-append", f"{cmdline} console=ttyAMA0 loglevel=5",
            *disk_args(disks)]
    if dt is not None:
        args += ["-dtb", str(dt)]
    (logs / f"{case}.cmd.txt").write_text(shlex.join(args) + "\n")
    log = logs / f"{case}.serial.log"
    with log.open("wb") as serial:
        run(*args, stdout=serial, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, timeout=140)
    result = log.read_text(errors="replace")
    require("Kernel panic" not in result, f"{case} guest kernel panic: {log}")
    return result


def confirm(result, case, *markers):
    for marker in markers:
        require(marker in result, f"{case} missing {marker!r}; see evidence/{case}.serial.log")


def negative(case, work, tools, fixture, package, kernel, raw, dt, logs):
    folder = work / case
    folder.mkdir()
    volumes = []
    for i, base in enumerate(raw):
        volume = folder / f"{i}.qcow2"
        run("qemu-img", "create", "-q", "-f", "qcow2", "-F", "raw", "-b", str(base), str(volume))
        volumes.append(volume)
    candidate = package
    if case in ("xbl", "persist", "super", "recovery", "corrupt"):
        candidate = folder / "package.zip"
        corrupt_package(package, candidate, case)
    initrd = folder / "recovery.cpio.gz"
    make_initrd(initrd, case, tools, fixture, candidate)
    cmdline = "androidboot.slot_suffix=_a"
    if case == "conflicting-slot":
        cmdline += " androidboot.slot_suffix=_b"
    result = boot(case, kernel, initrd, volumes, dt, cmdline, logs)
    confirm(result, case, "recovery_guest_exit=0", "recovery_installer_exit=1", NEGATIVE[case])
    require("Formatting userdata" not in result and " written read-back" not in result, f"{case} reached writes")
    with (logs / f"{case}.host.log").open("w") as evidence:
        for volume, base in zip(volumes, raw):
            mapping = json.loads(capture("qemu-img", "map", "--output=json", str(volume)))
            require(not any(m["depth"] == 0 and m.get("present", True) for m in mapping),
                    f"{case} wrote to {volume.name}")
            print(f"{base.name}: writable qcow2 overlay has zero allocated guest clusters", file=evidence)
        print("negative_safety=pass|disk_writes=0", file=evidence)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    tools = OUT / "tools-arm64"
    require(platform.system() == "Darwin" and platform.machine() == "arm64", "Apple arm64 host required")
    require(1 <= args.jobs <= 3, "use 1 to 3 concurrent HVF guests")
    logs = OUT / "evidence"
    logs.mkdir(exist_ok=True)
    package = OUT / "sailfish-5.3.0.22-hvf.zip"
    stage = capture("limactl", "shell", VM, "--", "mktemp", "-d", f"{BASE}/.fixture.XXXXXXXX")
    try:
        with tempfile.TemporaryDirectory(prefix=".hvf-", dir=OUT) as temporary:
            work = Path(temporary)
            initial, fixture = work / "data.ext4", work / "fixture"
            with_fixtures(stage, fixture, initial, package, tools)
            initial_kernel = work / "Image"
            unpack_boot(BOOT, initial_kernel, work / "reference.initrd")
            disks, missing, super_part, parts_e = make_disks(work, initial)
            happy = work / "happy.cpio.gz"
            make_initrd(happy, "happy", tools, fixture, package)
            good_dt, wrong_dt = make_dt(work, initial_kernel, happy, disks)
            print(capture("qemu-system-aarch64", "--version").splitlines()[0], flush=True)
            print(f"accel=hvf kernel_sha256={EXPECTED}", flush=True)
            with ThreadPoolExecutor(max_workers=args.jobs) as pool:
                jobs = [pool.submit(negative, case, work, tools, fixture, package, initial_kernel,
                                    (*disks[:2], missing) if case == "missing-efs" else disks,
                                    wrong_dt if case == "wrong-device" else good_dt, logs)
                        for case in NEGATIVE]
                for job in jobs:
                    job.result()
            targets = [*OPTIONAL, "boot"]
            option = "androidboot.slot_suffix=_a"
            baseline = protected_hashes(disks, super_part, parts_e)
            result = boot("happy", initial_kernel, happy, disks, good_dt, option, logs)
            confirm(result, "happy", "recovery_guest_exit=0", "recovery_installer_exit=0",
                    "Staging userdata-hosted ZIP in RAM", "Userdata complete and filesystem check passed",
                    "metadata=pass|uid=100000", "recovery_disk=pass", "recovery_cleanup=pass")
            for name in targets:
                confirm(result, "happy", f"{name}_a written read-back-sha256-ok")
            after_happy = protected_hashes(disks, super_part, parts_e)
            require(baseline == after_happy, "protected data changed on the first install")
            skip = work / "skip.cpio.gz"
            make_initrd(skip, "skip", tools, fixture, package)
            result = boot("skip", initial_kernel, skip, disks, good_dt, option, logs)
            confirm(result, "skip", "recovery_guest_exit=0", "recovery_installer_exit=0", "recovery_disk=pass")
            require(" written read-back-sha256-ok" not in result, "skip run rewrote a partition")
            for name in targets:
                confirm(result, "skip", f"{name}_a skip-already-matched")
            with (logs / "disk-hashes.txt").open("w") as evidence, zipfile.ZipFile(package) as archive:
                after = protected_hashes(disks, super_part, parts_e)
                for name in baseline:
                    print(f"{name} before={baseline[name]} after_happy={after_happy[name]}"
                          f" after_skip={after[name]}", file=evidence)
                require(baseline == after, "protected data changed on the replay")
                for name in targets:
                    payload = archive.read(f"{name}.img")
                    flashed = disk_region(disks[1], parts_e[f"{name}_a"], len(payload))
                    require(flashed == payload, f"{name}_a partition prefix differs")
                    print(f"{name}_a bytes={len(flashed)} sha256={sha(flashed)}", file=evidence)
                    if name == "boot":
                        (work / "read-back-boot-a.img").write_bytes(flashed)
            second_image = work / "read-back-Image"
            second_initrd = work / "read-back-initrd"
            second_cmd = unpack_boot(work / "read-back-boot-a.img", second_image, second_initrd)
            result = boot("second-boot", second_image, second_initrd, disks, None,
                          f"{second_cmd} {option}", logs)
            confirm(result, "second-boot", "marble_userdata=validation|options=ro,noload,noatime",
                    "options=rw,noatime|slot=_a", "marble_switch_root=exec|mode=userdata",
                    "second_boot=pass|pid=1|slot=_a|rootfs=ext4,rw|release=5.3.0.22")
            capacity = work / "disk-a-1024.raw"
            super_large, user_large = make_userdata(capacity, initial, 1024)
            large_disks = (capacity, *disks[1:])
            before_large = protected_hashes(large_disks, super_large, parts_e)
            result = boot("capacity-1024", initial_kernel, happy, large_disks, good_dt, option, logs)
            confirm(result, "capacity-1024", "recovery_guest_exit=0", "recovery_disk=pass",
                    "Userdata complete and filesystem check passed",
                    f"/{user_large.sectors // 8} blocks")
            require(before_large == protected_hashes(large_disks, super_large, parts_e),
                    "protected data changed during 1 TiB test")
            print(f"MARBLE_RECOVERY_ZIP_ENGINE_QEMU_PASS negative={len(NEGATIVE)}", flush=True)
    finally:
        remote("sudo", "-n", "rm", "-rf", "--", stage)


if __name__ == "__main__":
    main()
