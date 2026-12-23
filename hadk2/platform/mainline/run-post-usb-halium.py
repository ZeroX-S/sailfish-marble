#!/usr/bin/env python3
"""Launch one verified Marble RAM trial and collect its USB runtime evidence."""

import argparse
import gzip
import hashlib
import importlib.util
import io
from pathlib import Path
import re
import shlex
import struct
import subprocess
import sys
import tarfile
import time
from urllib.error import URLError
from urllib.request import ProxyHandler, build_opener
from uuid import UUID


MAINLINE = Path(__file__).resolve().parent
PLATFORM = MAINLINE.parent
PHONE = "192.168.231.1"
MARBLE_LOAD = 0xA76400000
V9_PARTITIONS = {"boot_b", "vendor_boot_b", "dtbo_b"}


def read_fields(path):
    return dict(line.split("=", 1) for line in path.read_text().splitlines() if "=" in line)


def boot_fingerprints(text):
    entries = re.findall(r"^([0-9a-f]{64})  /dev/disk/by-partlabel/(\w+)$", text, re.M)
    if len(entries) != len(V9_PARTITIONS) or {label for _, label in entries} != V9_PARTITIONS:
        raise ValueError("Expected one SHA-256 for each of boot_b, vendor_boot_b and dtbo_b")
    return {label: checksum for checksum, label in entries}


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def manifest_digest(path):
    sums = path.parent.joinpath("SHA256SUMS").read_text().splitlines()
    expected = [match[1] for row in sums
                if (match := re.fullmatch(r"([0-9a-f]{64}) [ *]" + re.escape(path.name), row))]
    if len(expected) != 1:
        raise ValueError(f"{path.name} has no unique digest in its manifest")
    return expected[0]


def checked_digest(path):
    if manifest_digest(path) != digest(path):
        raise ValueError(f"{path.name} does not match its manifest")


def verified_image(path):
    checked_digest(path)
    with path.open("rb") as stream:
        header = stream.read(4096)
    if header[:8] != b"ANDROID!" or len(header) != 4096 or struct.unpack_from("<I", header, 40)[0] != 4:
        raise ValueError(f"{path.name} is not an Android v4 transport")
    return header


def local_helper(filename):
    spec = importlib.util.spec_from_file_location(filename.stem, filename)
    helper = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(helper)
    return helper


def validated_fit(path, header, bootstrap, kgsl=False, panel_0d_0b=False):
    size, ramdisk_size, _, header_size = struct.unpack_from("<4I", header, 8)
    if ramdisk_size or header_size != 1584 or not 40 <= size <= path.stat().st_size - len(header):
        raise ValueError("Expected a single FIT payload in the Android v4 transport")
    with path.open("rb") as stream:
        stream.seek(len(header))
        blob = stream.read(size)
    validated_fit_blob(blob, read_fields(bootstrap), manifest_digest(bootstrap.parent / "rootfs.cpio.gz"),
                       kgsl=kgsl, panel_0d_0b=panel_0d_0b)


def validated_fit_blob(blob, manifest, expected_ramdisk, kgsl=False, panel_0d_0b=False):
    helper = local_helper(MAINLINE / "build-fit-ram-boot.py")
    props = helper.fit_properties(blob)
    address = struct.pack(">Q", MARBLE_LOAD)
    for name, value in (
        ("/configurations/default", b"marble\0"),
        ("/configurations/marble/kernel", b"kernel\0"),
        ("/configurations/marble/ramdisk", b"ramdisk\0"),
        ("/configurations/marble/fdt", b"fdt\0"),
        ("/images/kernel/arch", b"arm64\0"),
        ("/images/kernel/load", address),
        ("/images/kernel/entry", address),
    ):
        if props.get(name) != value:
            raise ValueError(f"Unexpected post-USB FIT property {name}")
    for component in ("kernel", "ramdisk", "fdt"):
        node = f"/images/{component}/"
        if (props[f"{node}hash-1/algo"] != b"sha256\0" or
                props[f"{node}hash-1/value"] != hashlib.sha256(props[f"{node}data"]).digest()):
            raise ValueError(f"FIT {component} digest does not match its payload")
    if bytes(props["/images/ramdisk/hash-1/value"]).hex() != expected_ramdisk:
        raise ValueError("Embedded initramfs does not match the selected bootstrap manifest")
    rtc = manifest.get("rtc") == "read-at-boot"
    if kgsl or panel_0d_0b or rtc:
        kernel_sha = manifest.get("kernel_image_sha256")
        compression = props.get("/images/kernel/compression")
        if compression == b"gzip\0":
            with gzip.GzipFile(fileobj=io.BytesIO(props["/images/kernel/data"])) as image:
                computed = hashlib.file_digest(image, "sha256").hexdigest()
        elif compression == b"none\0":
            computed = hashlib.sha256(props["/images/kernel/data"]).hexdigest()
        else:
            raise ValueError("Unsupported FIT kernel compression")
        if computed != kernel_sha:
            raise ValueError("Embedded kernel does not match the selected bootstrap manifest")
    if kgsl:
        helper.verify_kgsl_device_tree(bytes(props["/images/fdt/data"]))
    if panel_0d_0b:
        helper.verify_panel_0b_device_tree(bytes(props["/images/fdt/data"]))
    if rtc:
        helper.verify_rtc_read_at_boot(bytes(props["/images/fdt/data"]))


def validate(args):
    verified_image(args.stage1)
    header = verified_image(args.transport)
    stage1 = read_fields(args.stage1.parent / "SOURCE")
    capsule = getattr(args, "ufs_boot", None)
    if capsule:
        checked_digest(args.stage1.parent / "SOURCE")
        helper = local_helper(MAINLINE / "prepare-ufs-fit-capsule.py")
        fields = helper.validate(capsule)
        if fields.get("boot_default", "mainline") != "mainline":
            raise ValueError("V9-default loader requires the native V9 fallback probe")
        helper.verify_loader(args.stage1, capsule)
        if (stage1.get("mode") != "ufs-fit" or
                stage1.get("capsule_manifest_sha256") != digest(capsule / "SHA256SUMS") or
                (capsule / "bootstrap.SOURCE").read_bytes() != args.bootstrap_source.read_bytes()):
            raise ValueError("UFS loader, capsule and selected bootstrap differ")
        with args.transport.open("rb") as stream:
            stream.seek(4096)
            fit = stream.read(struct.unpack_from("<I", header, 8)[0])
        if hashlib.sha256(fit).hexdigest() != fields["fit_sha256"]:
            raise ValueError("UFS capsule and selected FIT transport differ")
    elif stage1.get("mode") != "post-usb" or int(stage1["fit_transport_bytes"]) != args.transport.stat().st_size:
        raise ValueError("U-Boot and FIT transport size guards differ")
    checked_digest(args.bootstrap_source)
    manifest = read_fields(args.bootstrap_source)
    run_id = manifest.get("run_id", "")
    archive_source = manifest.get("archive_source", "usb")
    if (not re.fullmatch(r"[a-f0-9]{16}", run_id) or manifest.get("profile") != "physical"
            or manifest.get("kernel_release") != "7.2.8"):
        raise ValueError("Expected a physical 7.2.8 bootstrap manifest")
    if archive_source not in {"usb", "userdata", "sidecar"}:
        raise ValueError("Unexpected archive source in the bootstrap manifest")
    if capsule and archive_source != "sidecar":
        raise ValueError("UFS loading requires the private sidecar root")
    if args.development and manifest.get("development") != "usb-key-only":
        raise ValueError("Selected bootstrap does not provide a USB development session")
    if args.identity:
        fingerprint = subprocess.check_output(
            ["ssh-keygen", "-l", "-E", "sha256", "-f", str(args.identity)], text=True, timeout=5
        ).split()
        if len(fingerprint) < 2 or fingerprint[1] != manifest.get("ssh_key_fingerprint"):
            raise ValueError("SSH identity does not match the selected bootstrap")
        with args.arm32_fixture.open("rb") as stream:
            elf_header = stream.read(20)
        if elf_header[:6] != b"\x7fELF\x01\x01" or elf_header[18:20] != b"\x28\x00":
            raise ValueError("Expected a little-endian ARM32 ELF fixture")
    validated_fit(args.transport, header, args.bootstrap_source, getattr(args, "kgsl", False),
                  getattr(args, "panel_0d_0b", False))
    if args.archive is None:
        if archive_source != "sidecar":
            raise ValueError("--archive is required unless the bootstrap uses a sidecar root")
    elif (str(args.archive.stat().st_size) != manifest.get("archive_bytes")
          or digest(args.archive) != manifest.get("archive_sha256")):
        raise ValueError("R5 archive does not match the bootstrap manifest")
    return run_id, archive_source


def fastboot_endpoints():
    try:
        listing = subprocess.run(["fastboot", "devices", "-l"], capture_output=True, text=True, timeout=5)
    except subprocess.TimeoutExpired:
        return {}
    endpoints = {}
    for line in listing.stdout.splitlines():
        fields = line.split()
        if len(fields) >= 3 and fields[1] == "fastboot" and fields[2].startswith("usb:"):
            endpoints[fields[0]] = fields[2]
    return endpoints


def stock_location(device, args):
    def find_stock():
        location = fastboot_endpoints().get(args.serial)
        if location:
            result = device.call("fastboot", args.serial, "getvar", "product", timeout=3)
            if not result.returncode and "product: marble" in (result.stdout + result.stderr).splitlines():
                return location
        return None

    if args.await_stock:
        print("marble_post_usb_halium=waiting|stage=stock-fastboot", flush=True)
        location = device.wait_for(find_stock, args.await_stock)
    else:
        location = find_stock()
    if not location:
        raise RuntimeError("verified stock Marble Fastboot USB endpoint unavailable")
    return location


def stage(device, args, location):
    def command(serial, log, *argv):
        result = device.call("fastboot", serial, *argv, timeout=35)
        text = result.stdout + result.stderr
        (args.output / log).write_text(text)
        print(text, end="", flush=True)
        if result.returncode or "creating boot image" in text:
            raise RuntimeError(f"{log} failed or changed the transport")

    def find_uboot():
        for serial, candidate in fastboot_endpoints().items():
            if candidate != location:
                continue
            query = device.call("fastboot", serial, "getvar", "version-bootloader", timeout=3)
            if not query.returncode and re.search(r"^version-bootloader:\s+U-Boot\b",
                                                   query.stdout + query.stderr, re.M):
                return serial
        return None

    command(args.serial, "abl.log", "boot", str(args.stage1))
    if getattr(args, "ufs_boot", None):
        print("marble_ufs_boot=started|source=verified-userdata-files", flush=True)
        return
    serial = device.wait_for(find_uboot, 35)
    if not serial:
        raise RuntimeError("U-Boot did not enumerate")
    command(serial, "stage.log", "stage", str(args.transport))
    command(serial, "continue.log", "continue")


def probe_development(args, run_id, boot_id):
    payload = io.BytesIO()
    expected = boot_fingerprints(args.v9_fingerprints.read_text()) if args.v9_fingerprints else None
    with tarfile.open(fileobj=payload, mode="w") as archive:
        archive.add(MAINLINE / "probe-phone-halium-development.sh", arcname="probe.sh")
        archive.add(args.arm32_fixture, arcname="arm32-probe")
        if expected:
            archive.add(MAINLINE / "phone-v9-boot-fingerprints.sh", arcname="fingerprints.sh")
        if args.collect_inventory:
            archive.add(PLATFORM / "halium/parity/probe-runtime.sh", arcname="inventory.sh")
            archive.add(MAINLINE / "phone-native-wlan-audio.sh", arcname="wlan-audio.sh")
            archive.add(MAINLINE / "phone-graphics-smoke.sh", arcname="graphics.sh")
            archive.add(MAINLINE / "phone-native-modem.sh", arcname="modem.sh")
            archive.add(MAINLINE / "probe-phone-camera-readiness.sh", arcname="camera.sh")
    remote = """
set -eu
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$1" ]
[ -f /marble-net/session-kept ]
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
dir=$(mktemp -d /run/marble-host-probe.XXXXXX)
/marble-net/.watchdog/busybox tar -xf - -C "$dir"
chmod 700 "$dir/arm32-probe"
result=0
sh "$dir/probe.sh" "$2" "$1" "$dir/arm32-probe" "$3" --rerun-self-test || result=$?
if [ -f "$dir/inventory.sh" ]; then
    /marble-net/.watchdog/busybox timeout 12 sh "$dir/inventory.sh" 5.3.0.26 "$1" || :
    /marble-net/.watchdog/busybox timeout 6 sh "$dir/wlan-audio.sh" --check || :
    /marble-net/.watchdog/busybox timeout 6 sh "$dir/graphics.sh" --check || :
    /marble-net/.watchdog/busybox timeout 6 sh "$dir/modem.sh" --check || :
    /marble-net/.watchdog/busybox timeout 20 sh "$dir/camera.sh" "$1" || :
fi
if [ -f "$dir/fingerprints.sh" ]; then
    sh "$dir/fingerprints.sh" mainline-ram "$1"
fi
exit "$result"
"""
    command = ["ssh", "-p", "2222", "-i", str(args.identity), "-o", "BatchMode=yes",
               "-o", "IdentitiesOnly=yes", "-o", "StrictHostKeyChecking=yes",
               "-o", f"UserKnownHostsFile={args.output / 'known_hosts'}",
               "-o", "ConnectTimeout=8", f"root@{PHONE}",
               shlex.join(["sh", "-c", remote, "marble-probe", boot_id, run_id,
                           digest(args.arm32_fixture)])]
    log = args.output / "development-ssh-probe.log"
    limit = (135 if expected else 55) + (55 if args.collect_inventory else 0)
    with log.open("wb") as stream:
        result = subprocess.run(command, input=payload.getvalue(), stdout=stream,
                                stderr=subprocess.STDOUT, timeout=limit)
    report = log.read_text(errors="replace")
    print(report, end="", flush=True)
    if expected:
        witness = f"marble_v9_boot_fingerprints=ready|mode=mainline-ram|boot_id={boot_id}|slot=b|partitions=3"
        if witness not in report.splitlines():
            raise RuntimeError(f"slot-B fingerprints were not collected from this RAM boot; see {log}")
        actual = boot_fingerprints(report)
        different = sorted(label for label in expected if actual[label] != expected[label])
        if different:
            raise RuntimeError("installed v9 fingerprint changed: " + ", ".join(different))
        print(f"marble_v9_boot_fingerprints=matched|boot_id={boot_id}|slot=b|partitions=3", flush=True)
    if result.returncode:
        raise RuntimeError(f"physical development probe exited {result.returncode}; see {log}")


def monitor(args, run_id, server):
    opener = build_opener(ProxyHandler({}))
    deadline = time.monotonic() + args.seconds
    phase = None
    pinned = False

    def get(name):
        try:
            with opener.open(f"http://{PHONE}:8080/{name}", timeout=2) as response:
                return response.read(1024 * 1024)
        except (OSError, URLError):
            return b""

    while time.monotonic() < deadline:
        route = subprocess.run(["route", "-n", "get", PHONE], capture_output=True, text=True, timeout=3)
        if re.search(r"interface:\s+en\d+\b", route.stdout):
            status = get("status").decode("ascii", "replace").strip()
            boot_id = re.search(r"\|boot_id=([0-9a-f-]{36})(?:\||$)", status)
            if f"|id={run_id}|" in status and boot_id and UUID(boot_id[1]) != args.prior_boot_id:
                (args.output / "status.log").write_text(status + "\n")
                if status.split("|")[0] != phase:
                    phase = status.split("|")[0]
                    print(status, flush=True)
                names = ("kernel.log", "halium.log", "droid-hal-init.log", "android-init.log",
                         "android-kmsg.log", "halium-lxc.log", "diagnostic-kernel.log",
                         "runtime-health.log")
                reports = {name: get(name) for name in names}
                for name, body in reports.items():
                    if body:
                        (args.output / name).write_bytes(body)
                if (args.development and not pinned
                        and b"marble_mainline_halium_development=ssh-ready" in get("ssh-session")):
                    subprocess.run([sys.executable, str(MAINLINE / "pin-phone-halium-development.py"),
                                    run_id, str(args.prior_boot_id), str(args.output / "known_hosts")],
                                   check=True)
                    pinned = True
                    if not args.observe_halium:
                        return
                    deadline = min(deadline, time.monotonic() + args.observe_halium)
                report = reports["halium.log"].decode("ascii", "replace")
                physical = f"boot_id={boot_id[1]}|profile=physical|board=marble|kernel=7.2.8" in report
                api32 = "marble_halium_sailfish_android_api=32" in report
                if args.development:
                    if (pinned and physical and api32 and "marble_mainline_halium_binder=ready|mode=binderfs|" in report
                            and f"halium-ready|id={run_id}|boot_id={boot_id[1]}|board=marble|kernel=7.2.8|" in report):
                        if args.identity:
                            probe_development(args, run_id, boot_id[1])
                        print("marble_post_usb_halium=ready|scope=physical-development", flush=True)
                        return
                    if pinned and "marble_halium_sailfish_systemd=blocked" in report:
                        if args.identity:
                            probe_development(args, run_id, boot_id[1])
                        raise RuntimeError("Android startup failed after pinning the RAM SSH session")
                elif (physical and api32
                      and "marble_halium_sailfish_systemd=ready|vendor=real|rollback=verified" in report):
                    return
                if "=blocked" in status or (not args.development and
                                            "marble_halium_sailfish_systemd=blocked" in report):
                    raise RuntimeError("phone reported a failed RAM stage")
        if server is not None and server.poll() is not None:
            raise RuntimeError("USB ECM archive server exited")
        time.sleep(1)
    if pinned:
        raise RuntimeError("SSH session pinned but physical Halium readiness not observed in time")
    raise RuntimeError("timed out waiting for the RAM-stage witness")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("stage1", "transport", "bootstrap-source", "output"):
        parser.add_argument(f"--{name}", required=True, type=Path)
    parser.add_argument("--archive", type=Path,
                        help="R5 archive for USB and staged-archive boots; optional for sidecar roots")
    parser.add_argument("--ufs-boot", type=Path,
                        help="boot the matching UFS loader without a second USB download")
    parser.add_argument("--serial", required=True)
    parser.add_argument("--prior-boot-id", required=True, type=UUID)
    parser.add_argument("--development", action="store_true", help="wait for the boot-scoped SSH pin")
    parser.add_argument("--kgsl", action="store_true", help="require the Marble vendor KGSL device tree")
    parser.add_argument("--panel-0d-0b", action="store_true", help="require the M16T 36 0d 0b panel device tree")
    parser.add_argument("--observe-halium", type=int, default=0,
                        help="maximum seconds after pinning SSH to collect the real Android result")
    parser.add_argument("--identity", type=Path, help="local USB development private key for the ARM32 probe")
    parser.add_argument("--arm32-fixture", type=Path, help="static ARM32 fixture that exits with status 42")
    parser.add_argument("--v9-fingerprints", type=Path,
                        help="compare the installed slot-B boot digests to this earlier v9 readback")
    parser.add_argument("--collect-inventory", action="store_true",
                        help="capture passive graphics, input, WLAN and audio readiness")
    parser.add_argument("--await-stock", type=int, default=0,
                        help="wait this long for the pinned original Fastboot device")
    parser.add_argument("--seconds", type=int, default=460)
    args = parser.parse_args()
    if args.seconds <= 0:
        parser.error("--seconds must be positive")
    if args.await_stock < 0:
        parser.error("--await-stock must be nonnegative")
    if args.observe_halium < 0 or (args.observe_halium and not args.development):
        parser.error("--observe-halium must be nonnegative and requires --development")
    if bool(args.identity) != bool(args.arm32_fixture) or (args.identity and not args.observe_halium):
        parser.error("--identity and --arm32-fixture must be used together with --observe-halium")
    if args.v9_fingerprints and not args.identity:
        parser.error("--v9-fingerprints requires the development SSH probe")
    if args.collect_inventory and not args.identity:
        parser.error("--collect-inventory requires the development SSH probe")
    try:
        if args.v9_fingerprints:
            boot_fingerprints(args.v9_fingerprints.read_text())
        run_id, archive_source = validate(args)
        device = local_helper(PLATFORM / "run-temporary-boot.py")
        location = stock_location(device, args)
        device.verify_fastboot(args.serial)
        device.verify_fastboot_power(args.serial)
        args.output.mkdir()
        with (args.output / "archive-server.log").open("wb") as log:
            server = None
            if archive_source == "usb":
                server = subprocess.Popen([sys.executable, str(PLATFORM / "serve-netboot-root.py"),
                                           run_id, str(args.archive)], stdout=log, stderr=subprocess.STDOUT)
            else:
                log.write(f"marble_netboot_archive_server=disabled|archive_source={archive_source}\n".encode())
                log.flush()
            try:
                stage(device, args, location)
                monitor(args, run_id, server)
            finally:
                if server is not None and server.poll() is None:
                    server.terminate()
                    server.wait(timeout=5)
    except (KeyError, OSError, ValueError, RuntimeError, struct.error, subprocess.SubprocessError) as error:
        parser.exit(1, f"marble_post_usb_halium=blocked|reason={error}\n")


if __name__ == "__main__":
    main()
