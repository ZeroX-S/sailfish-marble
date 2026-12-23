#!/usr/bin/env python3
"""Record the RAM rollback witness and independently verify installed v9."""

import argparse
from http.client import HTTPException
from pathlib import Path
import re
import shlex
import subprocess
import time
from urllib.error import URLError
from urllib.request import ProxyHandler, build_opener
from uuid import UUID


PHONE = "192.168.231.1"
ROLLBACK = "marble_halium_sailfish_systemd=ready|vendor=real|rollback=verified"
HTTP = build_opener(ProxyHandler({}))
ARCHIVES = Path(__file__).with_name("phone-halium-archives.txt")


def command(*argv, seconds=5):
    try:
        return subprocess.run(argv, capture_output=True, text=True, timeout=seconds)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(argv, 124, "", "timed out")


def identity(status):
    parts = status.strip().split("|")
    if not parts or parts[0] != "marble_halium_phone_stage=handoff":
        raise ValueError("expected a recorded RAM switch_root handoff")
    fields = dict(part.split("=", 1) for part in parts[1:])
    run_id = fields["id"]
    archive = fields["sha256"]
    if (fields["root"] != "switch-root" or not re.fullmatch(r"[0-9a-f]{16}", run_id)
            or not re.fullmatch(r"[0-9a-f]{64}", archive)):
        raise ValueError("invalid RAM handoff")
    return run_id, UUID(fields["boot_id"]), archive


def required_checksums(archive):
    manifests = [fields[1:] for line in ARCHIVES.read_text().splitlines()
                 if (fields := line.split()) and fields[0] == archive]
    if len(manifests) != 1 or not {"android-rootfs.img", "vendor.img"} <= set(manifests[0]):
        raise ValueError("no verified Android image list for this RAM archive")
    return {f"{name}: OK" for name in manifests[0]}


def verified_rollback(report, run_id, boot_id, checksums):
    marker = f"marble_mainline_halium_development=stopping|id={run_id}|boot_id={boot_id}"
    lines = report.splitlines()
    if marker not in lines:
        return False
    tail = lines[lines.index(marker) + 1:]
    if ROLLBACK not in tail:
        return False
    proof = tail[:tail.index(ROLLBACK)]
    return checksums <= set(proof)


def pinned_keys(output):
    return {fields[2] for line in output.splitlines()
            if not line.startswith("#") and len(fields := line.split()) >= 3
            and fields[1] == "ssh-ed25519"}


def get(name):
    try:
        with HTTP.open(f"http://{PHONE}:8080/{name}", timeout=2) as response:
            return response.read(1024 * 1024).decode("ascii", "replace")
    except (OSError, URLError, HTTPException):
        return ""


def ssh_options(key, known_hosts):
    return ("ssh", "-i", str(key), "-o", "BatchMode=yes", "-o", "IdentitiesOnly=yes",
            "-o", "StrictHostKeyChecking=yes", "-o", f"UserKnownHostsFile={known_hosts}",
            "-o", "ConnectTimeout=4")


def request_stop(args, run_id, boot_id):
    script = """
set -eu
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$1" ]
[ -f /marble-net/session-kept ]
read -r run profile board < /marble-net/mainline-identity
[ "$run" = "$2" ] && [ "$profile:$board" = physical:marble ]
[ "$(findmnt -nr -o FSTYPE --target /)" = tmpfs ]
exec systemctl start --no-block marble-halium-development-stop.service
"""
    argv = ssh_options(args.request_stop, args.run_dir / "known_hosts")
    result = command(*argv, "-p", "2222", f"root@{PHONE}",
                     shlex.join(["sh", "-c", script, "marble-return", str(boot_id), run_id]), seconds=10)
    (args.run_dir / "stop-request.log").write_text(result.stdout + result.stderr)
    if result.returncode:
        print(f"marble_ram_stop=request-unconfirmed|exit_status={result.returncode}", flush=True)


def installed_v9(args, ram_boot_id, run_id):
    script = """
set -eu
boot="$(cat /proc/sys/kernel/random/boot_id)"
[ "$boot" != "$1" ] && [ "$boot" != "$2" ]
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release
[ "$(uname -r)" = 5.10.245-gki-g992742f9cdcc ]
grep -q 'androidboot.slot_suffix[[:space:]]*=[[:space:]]*"_b"' /proc/bootconfig
rpm -q droid-config-marble-1.0-9.marble1.aarch64
pidof lipstick >/dev/null
printf 'marble_v9_installed=ready|release=5.3.0.22|boot_id=%s|slot=b|lipstick=running\n' "$boot"
early="marble_mainline_halium_early=[a-z-]+[|]id=$3[|]boot_id=$1[|]kernel=[0-9.]+[|]profile=physical"
late="marble_halium_runtime_health[|]id=$3[|]boot_id=$1[|]uptime=[0-9.]+[|]running=[0-9]+[|]interruptible=[0-9]+[|]uninterruptible=[0-9]+[|]zombie=[0-9]+"
usb="marble_mainline_halium_usb_release[|]id=$3[|]boot_id=$1[|](state=unbound[|]settle_seconds=5|state=skipped[|]reason=gadget-identity|state=unverified[|]reason=unbind)"
watchdog="marble_mainline_halium_watchdog=expired[|]id=$3[|]boot_id=$1[|]phase=sailfish-systemd"
markers=$(
    for file in /sys/fs/pstore/pmsg-ramoops-* /var/lib/systemd/pstore/pmsg-ramoops-*; do
        [ -f "$file" ] && [ -r "$file" ] || continue
        grep -aoE "$early|$late|$usb|$watchdog" "$file" || :
    done | tail -n 16
) || markers=
if [ -n "$markers" ]; then
    printf '%s\n' "$markers"
    printf 'marble_v9_pstore=matched|run=%s|ram_boot_id=%s\n' "$3" "$1"
else
    printf 'marble_v9_pstore=no-readable-matching-markers|run=%s|ram_boot_id=%s\n' "$3" "$1"
fi
"""
    argv = ssh_options(args.v9_identity, args.v9_known_hosts)
    result = command(*argv, f"defaultuser@{PHONE}",
                     shlex.join(["sh", "-c", script, "marble-v9", str(ram_boot_id),
                                 str(args.prior_v9_boot_id), run_id]), seconds=10)
    (args.run_dir / "v9-return.log").write_text(result.stdout + result.stderr)
    for line in result.stdout.splitlines():
        if not result.returncode and line.startswith("marble_v9_installed=ready|"):
            print(line, flush=True)
            return True
    return False


def observe(args, handoff, expected_keys, checksums, ram_done=False):
    run_id, boot_id, _ = handoff
    deadline = time.monotonic() + args.seconds
    v9_transport = v9_done = False
    if ram_done:
        print(f"marble_ram_return=verified|id={run_id}|boot_id={boot_id}|source=saved", flush=True)
    while time.monotonic() < deadline:
        tree = command("ioreg", "-p", "IOUSB", "-w", "0").stdout
        route = command("route", "-n", "get", PHONE).stdout
        if re.search(r"interface:\s+en\d+\b", route):
            if "Marble USB witness" in tree and not ram_done:
                try:
                    matching = identity(get("status")) == handoff
                except (KeyError, ValueError):
                    matching = False
                if matching:
                    report = get("halium.log")
                    if report:
                        (args.run_dir / "ram-return.log").write_text(report)
                    if verified_rollback(report, run_id, boot_id, checksums):
                        ram_done = True
                        print(f"marble_ram_return=verified|id={run_id}|boot_id={boot_id}", flush=True)
            if "Redmi Note 12 Turbo" in tree and not v9_done:
                seen = pinned_keys(command("ssh-keyscan", "-T", "2", "-t", "ed25519", PHONE).stdout)
                if seen == expected_keys:
                    if not v9_transport:
                        print("marble_v9_return=ssh-key-observed|installed-runtime=pending", flush=True)
                        v9_transport = True
                    if args.v9_identity:
                        v9_done = installed_v9(args, boot_id, run_id)
        if ram_done and v9_done:
            return
        if ram_done and v9_transport and not args.v9_identity:
            break
        time.sleep(1)
    raise RuntimeError(f"RAM rollback={'verified' if ram_done else 'unverified'}, "
                       f"installed v9={'verified' if v9_done else 'unverified'}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run-dir", required=True, type=Path)
    parser.add_argument("--v9-known-hosts", required=True, type=Path)
    parser.add_argument("--v9-identity", type=Path, help="optional passwordless installed-v9 SSH identity")
    parser.add_argument("--prior-v9-boot-id", type=UUID, help="installed v9 boot ID before the RAM trial")
    parser.add_argument("--request-stop", type=Path, metavar="RAM_KEY",
                        help="request controlled stop after verifying the live pinned RAM boot")
    parser.add_argument("--seconds", type=int, default=160)
    args = parser.parse_args()
    if args.seconds < 1:
        parser.error("--seconds must be positive")
    if args.v9_identity and not args.prior_v9_boot_id:
        parser.error("--v9-identity also requires --prior-v9-boot-id")
    try:
        handoff = identity((args.run_dir / "status.log").read_text())
        run_id, boot_id, archive = handoff
        checksums = required_checksums(archive)
        expected = pinned_keys(command("ssh-keygen", "-F", PHONE, "-f", str(args.v9_known_hosts)).stdout)
        if len(expected) != 1:
            raise ValueError("expected the previously pinned v9 ED25519 host key")
        saved_report = args.run_dir / "ram-return.log"
        ram_done = saved_report.is_file() and verified_rollback(
            saved_report.read_text(), run_id, boot_id, checksums
        )
        if args.request_stop and not ram_done:
            request_stop(args, run_id, boot_id)
        observe(args, handoff, expected, checksums, ram_done)
    except (KeyError, ValueError, OSError, RuntimeError) as error:
        parser.exit(1, f"marble_return=incomplete|reason={error}\n")


if __name__ == "__main__":
    main()
