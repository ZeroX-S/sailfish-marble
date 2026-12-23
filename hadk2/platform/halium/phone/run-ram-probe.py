#!/usr/bin/env python3
"""Start the identified Marble once from RAM and collect the USB witness."""

import argparse
import hashlib
import importlib.util
from pathlib import Path
import re
import subprocess
import sys
import time
from urllib.error import URLError
from urllib.request import ProxyHandler, build_opener


PLATFORM = Path(__file__).resolve().parents[2]
VERIFY_RELEASE = re.compile(r"[0-9]+(?:\.[0-9]+){3}")
VERIFY_ID = re.compile(r"[a-f0-9]{16}")
VERIFY_BOOT_ID = re.compile(r"[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}")
READY = "marble_halium_sailfish_systemd=ready|vendor=real|rollback=verified"


def legacy_fastboot():
    spec = importlib.util.spec_from_file_location(
        "marble_temporary_boot", PLATFORM / "run-temporary-boot.py"
    )
    helper = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(helper)
    return helper


def verify_digest(path, expected):
    with path.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != expected:
            raise ValueError(f"SHA-256 mismatch for {path.name}")


def await_witness(args, server):
    opener = build_opener(ProxyHandler({}))
    base_url = "http://192.168.231.1:8080/"
    deadline = time.monotonic() + args.timeout
    trial_id = None
    while time.monotonic() < deadline:
        if server.poll() is not None:
            raise RuntimeError("the USB archive server stopped before the witness completed")
        try:
            with opener.open(base_url + "status", timeout=2) as response:
                status = response.read(4096).decode("ascii", "replace")
            fields = dict(part.split("=", 1) for part in status.strip().split("|") if "=" in part)
            boot_id = fields.get("boot_id", "")
            if fields.get("id") == args.run_id and VERIFY_BOOT_ID.fullmatch(boot_id):
                if boot_id == args.boot_id:
                    raise RuntimeError("the boot ID still belongs to the installed system")
                trial_id = boot_id
                (args.output / "usb-status.log").write_text(status)
                if fields.get("marble_halium_phone_stage") == "blocked":
                    raise RuntimeError(f"RAM staging failed: {fields.get('reason', 'unknown')}")
            if trial_id is not None:
                if args.development:
                    with opener.open(base_url + "ssh-host-key.pub", timeout=2) as response:
                        host_key = response.read(400).decode("ascii", "strict").strip()
                    if not re.fullmatch(r"ssh-ed25519 [A-Za-z0-9+/=]+(?: [^\r\n]+)?", host_key):
                        raise RuntimeError("invalid USB SSH host key")
                    key_type, key_body, *_ = host_key.split()
                    (args.output / "known_hosts").write_text(f"[192.168.231.1]:2222 {key_type} {key_body}\n")
                    return trial_id
                with opener.open(base_url + "halium.log", timeout=2) as response:
                    report = response.read(512 * 1024).decode("utf-8", "replace")
                (args.output / "device-halium.log").write_text(report)
                lines = set(report.splitlines())
                if f"marble_halium_witness=starting|boot_id={trial_id}" in lines:
                    if READY in lines:
                        identity = f"marble_halium_sailfish_identity=ready|os=Sailfish-{args.release}|pid1=systemd"
                        if identity not in lines or "marble_halium_sailfish_android_api=32" not in lines:
                            raise RuntimeError("the witness did not identify the expected release and Android API")
                        return trial_id
                    if "marble_halium_sailfish_systemd=blocked|" in report:
                        raise RuntimeError("the device reported a failed Halium witness")
        except (TimeoutError, URLError):
            pass
        time.sleep(1)
    raise RuntimeError("no terminal witness arrived over USB ECM")


def run(args):
    verify_digest(args.boot_image, args.boot_sha256)
    verify_digest(args.archive, args.archive_sha256)
    args.output.mkdir()
    fastboot = legacy_fastboot()
    if not fastboot.wait_for(lambda: fastboot.fastboot_present(args.serial), 45):
        raise RuntimeError("the selected phone did not appear in bootloader Fastboot")
    try:
        fastboot.verify_fastboot(args.serial)
        fastboot.verify_fastboot_power(args.serial)
        with (args.output / "host-transfer.log").open("w") as log:
            command = [
                sys.executable, str(PLATFORM / "serve-netboot-root.py"),
                args.run_id, str(args.archive),
            ]
            with subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=log, stderr=log) as server:
                try:
                    result = fastboot.call("fastboot", args.serial, "boot", str(args.boot_image), timeout=45)
                    (args.output / "fastboot.log").write_text(result.stdout + result.stderr)
                    if result.returncode:
                        raise RuntimeError(f"Fastboot boot exited {result.returncode}")
                    boot_id = await_witness(args, server)
                finally:
                    if server.poll() is None:
                        server.terminate()
        if args.development:
            print(f"marble_halium_development=ready|ssh_port=2222|boot_id={boot_id}")
        else:
            print(f"marble_halium_phone=ready|release={args.release}|api=32|boot_id={boot_id}")
    except (OSError, RuntimeError):
        if fastboot.fastboot_present(args.serial) and fastboot.restore_from_fastboot(args.serial):
            print("marble_halium_phone_recovery=fastboot-reboot-requested", file=sys.stderr)
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--run-id", required=True)
    parser.add_argument("--boot-id", required=True, help="boot ID read from the installed Sailfish system")
    parser.add_argument("--release", required=True)
    parser.add_argument("--boot-image", type=Path, required=True)
    parser.add_argument("--boot-sha256", required=True)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--archive-sha256", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--development", action="store_true", help="collect the RAM boot's USB SSH host key")
    parser.add_argument("--timeout", type=int, default=440)
    args = parser.parse_args()
    if not VERIFY_ID.fullmatch(args.run_id) or not VERIFY_BOOT_ID.fullmatch(args.boot_id):
        parser.error("expected a hexadecimal run ID and the installed system's boot UUID")
    if args.timeout <= 0 or not VERIFY_RELEASE.fullmatch(args.release):
        parser.error("expected a positive timeout and a Sailfish release")
    try:
        run(args)
    except (OSError, ValueError, RuntimeError) as error:
        parser.exit(1, f"marble_halium_phone=blocked|reason={error}\n")
    except KeyboardInterrupt:
        parser.exit(130, "marble_halium_phone=stopped|reason=monitor-interrupted\n")


if __name__ == "__main__":
    main()
