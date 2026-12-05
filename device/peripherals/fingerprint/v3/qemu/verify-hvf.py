"""Boot independent write-discarding HVF snapshots. All inputs are regular files."""
import argparse
import base64
import hmac
import os
from pathlib import Path
import subprocess

cases = {
    "error": "STOCK_FPSLAVE_HANDLED_FAILURE",
    "verify-error": "STOCK_FPSLAVE_HANDLED_VERIFY_FAILURE",
    "keymint-error": "KEYMINT_COMPUTE_FAILURE_BLOCKED_HAL",
    "real": "ORIGINAL_QTI_NO_QTEE_FAIL_CLOSED",
    "positive": "MARBLE_FINGERPRINT_GK_V2_QEMU_PASS",
}

parser = argparse.ArgumentParser()
parser.add_argument("image", type=Path)
parser.add_argument("kernel", type=Path)
parser.add_argument("evidence", type=Path)
parser.add_argument("--ssd-image", type=Path, required=True)
parser.add_argument("--case", choices=cases, action="append")
args = parser.parse_args()
if not all(p.is_file() for p in (args.image, args.kernel, args.ssd_image)):
    parser.error("supply the guest image, paired kernel and synthetic GPT SSD as regular files")
args.evidence.mkdir(parents=True, exist_ok=True)
environment = {**os.environ, "TMPDIR": str(args.evidence.resolve())}
seed = b"QEMU-KEYMINT-SEED!!!!!!!!!!!!!!!"
nonce = b"QEMU-KEYMINT-NONCE!!!!!!!!!!!!!!"
canaries = (seed, nonce, hmac.digest(seed, nonce, "sha256"), hmac.digest(b"", nonce, "sha256"))
for mode in args.case or cases:
    marker = cases[mode]
    cmd = ["qemu-system-aarch64", "-machine", "virt,accel=hvf", "-cpu", "host",
           "-smp", "3", "-m", "1536", "-nodefaults", "-display", "none", "-nic", "none",
           "-monitor", "none", "-serial", "stdio", "-no-reboot", "-device", "qemu-xhci,id=xhci",
           "-drive", f"file={args.image.resolve()},snapshot=on,if=none,format=raw,id=sf",
           "-device", "usb-storage,bus=xhci.0,drive=sf",
           "-drive", f"file={args.ssd_image.resolve()},readonly=on,if=none,format=raw,id=ssd",
           "-device", "usb-storage,bus=xhci.0,drive=ssd", "-kernel", str(args.kernel.resolve()),
           "-append", f"worker9b.case={mode} console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw "
                      "init=/usr/lib/systemd/systemd systemd.unit=fp-unit-test.service systemd.show_status=0 loglevel=4"]
    log = args.evidence / f"hvf-{mode}.log"
    with log.open("wb") as output:
        result = subprocess.run(cmd, stdout=output, stderr=subprocess.STDOUT, env=environment, timeout=150)
    transcript = log.read_bytes()
    if any(form in transcript for value in canaries
           for form in (value, value.hex().encode(), base64.b64encode(value))):
        raise SystemExit(f"{mode} leaked a KeyMint fixture value")
    lines = transcript.decode(errors="replace").splitlines()
    required = {marker, "KEYMINT_SECRET_LOG_AUDIT_OK"}
    if mode == "positive":
        required.update(("KEYMINT_AIDL_V1_ROUND_TRIP_OK", "KEYMINT_EMPTY_SEED_ROUND_TRIP_OK",
                         "HIDL_EMPTY_DELETE_REJECTED_OK", "PRIVATE_SSD_DEFERRED_REMOVAL_OK",
                         "PRIVATE_HAL_STOP_RESTART_OK", "TAMPERED_MAC_REJECTED", "Added", "Identified"))
    if mode == "real":
        required.update(("keymint QTI keymaster TA load failed", "keymint-init transaction=0 status=-110"))
    if (result.returncode or required.difference(lines)
            or any(line.startswith("FAIL step=") for line in lines)):
        raise SystemExit(f"{mode} failed; see {log}")
    print(mode, marker, flush=True)
