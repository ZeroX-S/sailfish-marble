#!/usr/bin/env python3
"""Try a verified boot image once and verify return to the installed LineageOS."""

import argparse
import glob
import hashlib
import os
from pathlib import Path
import re
import select
import struct
import subprocess
import sys
import termios
import time
import tty
from urllib.error import URLError
from urllib.request import build_opener, ProxyHandler
import zlib


def call(tool, serial, *args, timeout=8):
    try:
        return subprocess.run(
            [tool, "-s", serial, *args], stdin=subprocess.DEVNULL,
            capture_output=True, text=True, errors="replace", timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(args, 124, "", "Timed out")


def android_state(serial):
    result = call("adb", serial, "shell", "getprop")
    if result.returncode:
        return None
    properties = dict(re.findall(r"^\[(.*?)\]: \[(.*?)\]$", result.stdout, re.M))
    if (properties.get("ro.product.device"), properties.get("ro.product.model"),
        properties.get("ro.lineage.version"), properties.get("ro.boot.slot_suffix"),
        properties.get("sys.boot_completed")) != (
        "marble", "23049RAD8C", "22.2-20251007-NIGHTLY-marble", "_b", "1"
    ):
        return None
    boot = call("adb", serial, "shell", "cat", "/proc/sys/kernel/random/boot_id")
    if not boot.returncode and re.fullmatch(r"[a-f0-9-]{36}", boot.stdout.strip()):
        return boot.stdout.strip()
    return None


def fastboot_present(serial):
    result = call("fastboot", serial, "devices", timeout=5)
    return any(line.split()[:1] == [serial] for line in result.stdout.splitlines())


def wait_for(check, seconds):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        value = check()
        if value:
            return value
        time.sleep(1)
    return None


def verify_fastboot(serial):
    for key, expected in (("product", "marble"), ("current-slot", "b"),
                          ("unlocked", "yes"), ("is-userspace", "no")):
        result = call("fastboot", serial, "getvar", key)
        if result.returncode or f"{key}: {expected}" not in result.stderr.splitlines():
            raise RuntimeError(f"Fastboot {key} did not match {expected}: {result.stderr.strip()}")


def verify_fastboot_power(serial):
    result = call("fastboot", serial, "getvar", "battery-soc-ok")
    if result.returncode == 0:
        if re.search(r"^battery-soc-ok:\s*(?:yes|true)\s*$", result.stdout + result.stderr, re.M):
            return
        if re.search(r"^battery-soc-ok:\s*(?:no|false)\s*$", result.stdout + result.stderr, re.M):
            raise RuntimeError("Fastboot reports insufficient battery charge")
    result = call("fastboot", serial, "getvar", "battery-voltage")
    voltage = re.search(r"^battery-voltage:\s*(\d+)\s*(?:mV)?\s*$", result.stdout + result.stderr, re.M)
    if result.returncode == 0 and voltage:
        value = int(voltage[1])
        millivolts = value // 1000 if value > 10000 else value
        if 3700 <= millivolts <= 5000:
            return
    raise RuntimeError("Fastboot battery readiness could not be confirmed")


def restore_from_fastboot(serial):
    if not fastboot_present(serial):
        return False
    result = call("fastboot", serial, "getvar", "product")
    if "product: marble" not in result.stderr.splitlines():
        return False
    return call("fastboot", serial, "reboot").returncode == 0


def wait_for_android_restore(serial, fresh_android_boot, seconds):
    deadline = time.monotonic() + seconds
    fastboot_since = None
    while time.monotonic() < deadline:
        boot_id = fresh_android_boot()
        if boot_id:
            return boot_id, False
        if fastboot_present(serial):
            now = time.monotonic()
            if fastboot_since is None:
                fastboot_since = now
            elif now - fastboot_since >= 12 and restore_from_fastboot(serial):
                print("fastboot_recovery=reboot-requested", flush=True)
                return wait_for(fresh_android_boot, 100), True
        else:
            fastboot_since = None
        time.sleep(1)
    return None, False


def read_marker(original_ports, probe_id, seconds, native_usb=False):
    deadline = time.monotonic() + seconds
    if native_usb:
        marker = re.compile(
            rb"marble-native-usb\|phase=pid1\|id=" + probe_id.encode() +
            rb"\|boot_id=([a-f0-9-]{36})\|release=([0-9.]+)\r?\n"
        )
        early = f"marble-native-usb|phase=before-systemd|id={probe_id}".encode()
        descriptor = re.compile(rb"marble-pid1-" + probe_id.encode() +
                                rb"-([a-f0-9-]{36})-([0-9.]+)")
    else:
        marker = re.compile(
            rb"marble-ramdisk\|phase=usb\|id=" + probe_id.encode() +
            rb"\|boot_id=([a-f0-9-]{36})\|kernel=([A-Za-z0-9.+_-]+)"
            rb"\|udc=a600000\.dwc3\|sailfish_runtime=([A-Za-z0-9.]+)\r?\n"
        )
        early = None
    while time.monotonic() < deadline:
        if native_usb and sys.platform == "darwin":
            try:
                usb = subprocess.run(
                    ["ioreg", "-p", "IOUSB", "-l", "-w0"], stdin=subprocess.DEVNULL,
                    capture_output=True, timeout=3,
                )
            except subprocess.TimeoutExpired:
                pass
            else:
                found = descriptor.search(usb.stdout)
                if found:
                    print(f"usb_native_descriptor={found[0].decode()}", flush=True)
                    return found[1].decode(), found[2].decode()
        for port in sorted(set(glob.glob("/dev/cu.usbmodem*")) - original_ports):
            fd = None
            try:
                fd = os.open(port, os.O_RDONLY | os.O_NOCTTY | os.O_NONBLOCK)
                tty.setraw(fd)
                data = b""
                end = min(time.monotonic() + 4, deadline)
                while time.monotonic() < end and select.select([fd], [], [], 0.5)[0]:
                    new = os.read(fd, 4096)
                    if not new:
                        break
                    data = (data + new)[-8192:]
                    if early and early in data:
                        print(f"usb_port={port}\n{early.decode()}", flush=True)
                        early = None
                    match = marker.search(data)
                    if match:
                        print(f"usb_port={port}\n{match[0].decode()}", flush=True)
                        return match[1].decode(), match[2 if native_usb else 3].decode()
            except (OSError, termios.error):
                continue
            finally:
                if fd is not None:
                    os.close(fd)
        time.sleep(1)
    return None


def read_pstore_marker(serial, probe_id):
    marker = re.compile(
        r"marble-sailfish\|phase=ready\|id=" + probe_id +
        r"\|boot_id=([a-f0-9-]{36})\|release=([0-9.]+)\|pid1=systemd"
    )

    def find_marker():
        previous = call("adb", serial, "logcat", "-L", "-d", "-b", "main", "-v", "raw", "-s", "SailfishMarble:I")
        matches = [line for line in previous.stdout.splitlines() if f"id={probe_id}|" in line]
        match = marker.search("\n".join(matches))
        if not match:
            raw = call("adb", serial, "shell", "cat", "/sys/fs/pstore/pmsg-ramoops-0")
            match = marker.search(raw.stdout)
        if match:
            print(match[0], flush=True)
            return match.groups()
        return None

    return find_marker() or read_as_root(serial, find_marker)


def read_native_ecm(probe_id, log_path, seconds, full=False, evidence=None):
    deadline = time.monotonic() + seconds
    urls = ("http://192.168.231.1:8081/", "http://192.168.231.1:8080/") if full else ("http://192.168.231.1:8080/",)
    opener = build_opener(ProxyHandler({}))
    prefix = "marble_native_full" if full else "marble_native_ecm"
    suffix = r"\|homescreen=1" if full else ""
    ready = re.compile(
        rf"{prefix}=ready\|id={probe_id}\|pid1=systemd"
        r"\|boot_id=([0-9a-f-]{36})\|release=([0-9.]+)" + suffix
    )
    started = False
    while time.monotonic() < deadline:
        try:
            interfaces = subprocess.run(
                ["ifconfig", "-a"], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=3,
            ).stdout
        except subprocess.TimeoutExpired:
            continue
        if re.search(r"\binet 192\.168\.231\.2\s", interfaces):
            for url in urls:
                try:
                    with opener.open(url + "status", timeout=1) as reply:
                        status = reply.read(512).decode("ascii").strip()
                except (OSError, URLError, UnicodeDecodeError):
                    continue
                match = ready.fullmatch(status)
                pending = status.startswith(f"marble_native_ecm=starting|id={probe_id}|")
                active = status.startswith(f"{prefix}=starting|id={probe_id}|")
                failed = full and status.startswith(f"{prefix}=failed|id={probe_id}|")
                if not (match or pending or active or failed):
                    continue
                if not started:
                    print(status, flush=True)
                    started = True
                if log_path:
                    try:
                        with opener.open(url + "kernel.log", timeout=1) as reply:
                            log_path.write_bytes(reply.read(262_144))
                    except (OSError, URLError):
                        pass
                if match or failed:
                    if full and log_path:
                        captures = (
                            ("session.log", "device-native-session.log", 65_536),
                            ("hardware.log", "device-native-hardware.log", 65_536),
                            ("hal-storage.log", "device-native-hal-storage.log", 65_536),
                            ("gpu.log", "device-native-gpu.log", 65_536),
                            ("compositor.log", "device-native-compositor.log", 65_536),
                            ("display-weston.log", "device-native-weston.log", 65_536),
                            ("display-weston-gl.log", "device-native-weston-gl.log", 65_536),
                            ("display-renderer", "device-native-renderer-status.log", 4096),
                            ("display-qt-renderer", "device-native-qt-renderer-status.log", 4096),
                            ("display-gl-fallback", "device-native-gl-fallback.log", 4096),
                            ("display-settings.log", "device-native-settings.log", 65_536),
                            ("display-strace.log", "device-native-display-strace.log", 131_072),
                            ("display-status", "device-native-display-status.log", 1024),
                            ("display-settings.png", "device-native-settings.png", 16_777_216),
                            ("touch-status", "device-native-touch-status.log", 4096),
                            ("display-after-touch.png", "device-native-after-touch.png", 16_777_216),
                            ("lipstick-status", "device-native-lipstick-status.log", 4096),
                            ("lipstick-session.log", "device-native-lipstick-session.log", 65_536),
                            ("lipstick-client.log", "device-native-lipstick-client.log", 262_144),
                            ("lipstick-mce.log", "device-native-lipstick-mce.log", 65_536),
                            ("lipstick-input.log", "device-native-lipstick-input.log", 4096),
                            ("display-lipstick.png", "device-native-lipstick.png", 16_777_216),
                            ("display-lipstick-pager.png", "device-native-lipstick-pager.png", 16_777_216),
                            ("display-lipstick-launcher.png", "device-native-lipstick-launcher.png", 16_777_216),
                            ("lipstick-app-status", "device-native-lipstick-app-status.log", 4096),
                            ("display-lipstick-app.png", "device-native-lipstick-app.png", 16_777_216),
                            ("direct-kms-status", "device-direct-kms-status.log", 4096),
                            ("native-power.log", "device-native-power.log", 8192),
                            ("native-dsme.log", "device-native-dsme.log", 16_384),
                            ("native-audio.log", "device-native-audio.log", 8192),
                            ("native-battery.log", "device-native-battery.log", 8192),
                            ("native-haptics.log", "device-native-haptics.log", 8192),
                            ("native-nfc.log", "device-native-nfc.log", 8192),
                            ("native-wlan-prepare.log", "device-native-wlan-prepare.log", 8192),
                            ("native-wlan.log", "device-native-wlan.log", 16_384),
                            ("direct-display-policy.log", "device-direct-display-policy.log", 4096),
                            ("direct-input.log", "device-direct-input.log", 4096),
                            ("direct-lipstick-client.log", "device-direct-lipstick-fallback.log", 262_144),
                            ("direct-lipstick-session.log", "device-direct-lipstick-session.log", 65_536),
                            ("display-direct-lock.png", "device-direct-lock.png", 16_777_216),
                            ("display-direct-home.png", "device-direct-home.png", 16_777_216),
                            ("display-direct-launcher.png", "device-direct-launcher.png", 16_777_216),
                        )
                        for remote_name, local_name, size in captures:
                            try:
                                with opener.open(url + remote_name, timeout=1) as reply:
                                    content = reply.read(size)
                                    log_path.with_name(local_name).write_bytes(content)
                                    if evidence is not None:
                                        evidence[remote_name] = content
                            except OSError:
                                continue
                    print(f"native_ecm_witness={status}", flush=True)
                    return (match[1], match[2]) if match else None
        time.sleep(0.5)
    return None


def native_ui_problem(evidence, mode):
    def rendered_screen(name):
        png = evidence.get(name, b"")
        if len(png) <= 33 or not png.startswith(b"\x89PNG\r\n\x1a\n") or png[12:16] != b"IHDR":
            return False
        width, height, depth, color, compression, filtering, interlace = struct.unpack(">IIBBBBB", png[16:29])
        if (width, height, depth, compression, filtering, interlace) != (1080, 2400, 8, 0, 0, 0):
            return False
        if color not in (2, 6):
            return False
        chunks = []
        offset = 8
        while offset + 12 <= len(png):
            size, chunk = struct.unpack_from(">I4s", png, offset)
            end = offset + 12 + size
            if end > len(png):
                return False
            if chunk == b"IDAT":
                chunks.append(png[offset + 8:end - 4])
            if chunk == b"IEND":
                break
            offset = end
        else:
            return False
        channels = 3 if color == 2 else 4
        stride = 1 + width * channels
        pixels = zlib.decompressobj()
        try:
            rows = pixels.decompress(b"".join(chunks), stride * 2400 + 1)
        except zlib.error:
            return False
        if not pixels.eof or len(rows) != stride * height:
            return False
        # Alpha and PNG row-filter bytes can be nonzero in an otherwise black frame.
        for start in range(0, len(rows), stride):
            row = rows[start + 1:start + stride]
            if any(any(row[channel::channels]) for channel in range(3)):
                return True
        return False

    expected = b"marble_direct_kms=ready|owner=lipstick|backend=eglfs-kms|renderer=turnip|touch=passed"
    direct_ready = expected in evidence.get("direct-kms-status", b"")
    if mode == "direct-kms" or (mode == "launcher" and direct_ready):
        log = evidence.get("lipstick-client.log", b"")
        frames = ("display-direct-lock.png", "display-direct-home.png", "display-direct-launcher.png")
        if not direct_ready or not re.search(
            rb"marble_direct_kms=page-flipped\|.*prime=1", log
        ):
            return "Lipstick direct DRM/KMS page flips unavailable"
        if not all(rendered_screen(name) for name in frames) or len({evidence[name] for name in frames}) != 3:
            return "Lipstick direct display lock, home, or launcher capture unavailable"
        return None

    initial = "display-settings.png"
    after_touch = "display-after-touch.png"
    lipstick = "display-lipstick.png"
    pager = "display-lipstick-pager.png"
    launcher = "display-lipstick-launcher.png"
    app = "display-lipstick-app.png"
    if b"marble_native_display=ready|mode=wayland-drm-kms|app=jolla-settings" not in evidence.get(
        "display-status", b""
    ) or not rendered_screen(initial):
        return "native Settings scanout evidence unavailable"
    if b"marble_native_touch=ready|mode=evdev-injection|wayland_touch_down=yes|frame_changed=yes" not in evidence.get(
        "touch-status", b""
    ) or not rendered_screen(after_touch) or evidence[initial] == evidence[after_touch]:
        return "native Goodix-to-Wayland interaction evidence unavailable"
    if mode != "settings" and (
        b"marble_native_lipstick=captured|mode=wayland-drm-kms|buffer=submitted" not in evidence.get(
            "lipstick-status", b""
        ) or not rendered_screen(lipstick) or evidence[lipstick] in (evidence[initial], evidence[after_touch])
    ):
        return "native Lipstick scanout evidence unavailable"
    if mode != "settings" and (
        not rendered_screen(pager) or evidence[pager] == evidence[lipstick] or
        not re.search(rb"wl_touch[@#]\d+\.motion\(", evidence.get("lipstick-client.log", b""))
    ):
        return "native Lipstick edge-swipe evidence unavailable"
    if mode in ("launcher", "session") and (
        not rendered_screen(launcher) or evidence[launcher] == evidence[pager] or
        not re.search(rb"marble_native_lipstick_state[^\n]*launcherActive=true\|launcherShown=true",
                      evidence.get("lipstick-client.log", b""))
    ):
        return "native Lipstick app grid evidence unavailable"
    if mode == "session" and (
        not rendered_screen(app) or evidence[app] == evidence[launcher] or
        not re.search(rb"^marble_native_lipstick_app=captured\|app=jolla-settings\|pid=[1-9]\d*$",
                      evidence.get("lipstick-app-status", b""), re.M) or
        not re.search(rb'wl_shell_surface[@#]\d+\.set_class\("settings\.jolla-settings"\)',
                      evidence.get("lipstick-client.log", b""))
    ):
        return "native Lipstick-launched Settings evidence unavailable"
    return None


def wait_for_resident_session(probe_id, boot_id, receipt):
    watchdog_uptime = 255
    marker = re.compile(
        rf"marble_native_resident=ready\|id={probe_id}\|boot_id={boot_id}\|uptime=(\d+)\n"
    )
    opener = build_opener(ProxyHandler({}))
    with receipt.open("x", encoding="ascii") as file:
        file.write(f"{probe_id}|{boot_id}\n")

    def survived_watchdog():
        try:
            with opener.open("http://192.168.231.1:8080/resident-status", timeout=1) as reply:
                body = reply.read(256).decode("ascii")
        except (OSError, UnicodeDecodeError):
            return None
        match = marker.fullmatch(body)
        return body.strip() if match and int(match[1]) >= watchdog_uptime else None

    # A direct display session can request retention well before the watchdog expires.
    return wait_for(survived_watchdog, watchdog_uptime + 15)


def read_as_root(serial, read_marker):
    def uid():
        return call("adb", serial, "shell", "id", "-u", timeout=4).stdout.strip()

    original_uid = uid()
    if original_uid == "0":
        return read_marker()
    if original_uid != "2000":
        return None
    root = call("adb", serial, "root")
    if root.returncode:
        return None
    try:
        marker = read_marker() if wait_for(lambda: uid() == "0", 18) else None
    finally:
        restored = call("adb", serial, "unroot")
        if restored.returncode or not wait_for(lambda: uid() == original_uid, 18):
            raise RuntimeError("unrooted ADB did not reconnect")
    return marker


def read_preinit_marker(serial, probe_id, stage="sailfish"):
    if stage == "preflight":
        pattern = rf"marble-loader-{probe_id}-preflight-([a-z-]+)"
    else:
        pattern = rf"marble-preinit-{probe_id}-{stage}-([0-9.]+)"
    loader_pattern = rf"marble-loader-{probe_id}-(?:entered|prepared|fallback)"

    def from_domain():
        result = call("adb", serial, "shell", "cat", "/proc/sys/kernel/domainname")
        return re.fullmatch(pattern, result.stdout.strip()) if result.returncode == 0 else None

    def from_root():
        match = from_domain()
        if match:
            return match
        result = call("adb", serial, "shell", "dmesg")
        if result.returncode != 0:
            return None
        match = re.search(pattern + r"(?=\||\s*$)", result.stdout, re.M)
        if not match and stage == "systemd":
            for marker in dict.fromkeys(re.findall(loader_pattern, result.stdout)):
                print(f"temporary_boot_loader={marker}", flush=True)
        return match

    match = from_domain() or read_as_root(serial, from_root)
    if not match:
        return None
    print(f"temporary_boot_marker={match[0]}", flush=True)
    return match[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--sha256", required=True)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--probe-id", help="Run ID expected over CDC ACM.")
    modes.add_argument("--pstore-id", help="Run ID expected in pstore after the RAM system reboots.")
    modes.add_argument("--preinit-id", help="Run ID expected after the stock init witness chains to Android.")
    modes.add_argument("--systemd-id", help="Run ID expected after Sailfish systemd hands PID 1 to Android.")
    modes.add_argument("--preflight-id", help="Run ID for the private ramdisk and systemd loader check.")
    modes.add_argument("--native-usb-id", help="Run ID expected from Sailfish systemd PID 1 over USB.")
    modes.add_argument("--native-ecm-id", help="Run ID expected from Sailfish systemd PID 1 over USB Ethernet.")
    modes.add_argument("--native-full-id", help="Run ID expected after switching to a full Sailfish RAM root.")
    parser.add_argument("--native-ecm-log", type=Path, help="Save the latest early kernel log from USB Ethernet.")
    parser.add_argument("--require-native-ui", choices=("settings", "lipstick", "launcher", "session", "direct-kms"),
                        help="Require Settings interaction, Lipstick unlock, app grid, app launch, or direct panel output.")
    parser.add_argument("--keep-native-file", type=Path,
                        help="Open the verified session's retain gate through the USB archive server.")
    parser.add_argument("--from-fastboot", action="store_true",
                        help="Use the already connected bootloader without restarting into Android first.")
    parser.add_argument("--sailfish-runtime", help="Require this Sailfish shell runtime version.")
    parser.add_argument("image", type=Path)
    args = parser.parse_args()
    probe_id = (args.probe_id or args.pstore_id or args.preinit_id or args.systemd_id or
                args.preflight_id or args.native_usb_id or args.native_ecm_id or args.native_full_id)
    if probe_id and not re.fullmatch(r"[0-9a-f]{16}", probe_id):
        parser.error("probe ID must be 16 lowercase hexadecimal characters")
    if args.sailfish_runtime and not probe_id:
        parser.error("a Sailfish runtime check requires a probe ID")
    if args.require_native_ui and not (args.native_full_id and args.native_ecm_log):
        parser.error("--require-native-ui requires --native-full-id and --native-ecm-log")
    if args.keep_native_file and (
        args.require_native_ui not in ("lipstick", "launcher", "session", "direct-kms") or args.keep_native_file.exists()
    ):
        parser.error("--keep-native-file requires Lipstick verification and a fresh marker path")
    with args.image.open("rb") as stream:
        checksum = hashlib.file_digest(stream, "sha256").hexdigest()
    if checksum != args.sha256:
        raise RuntimeError(f"Image checksum differs: {checksum}")

    serial = args.serial
    if args.from_fastboot:
        verify_fastboot(serial)
        verify_fastboot_power(serial)
        initial_boot = "fastboot"
    else:
        initial_boot = android_state(serial)
        if not initial_boot:
            raise RuntimeError("Expected booted LineageOS 22.2 on marble slot B")
        battery = call("adb", serial, "shell", "cmd", "battery", "get", "level").stdout.strip()
        if not battery.isdecimal() or int(battery) < 40:
            raise RuntimeError(f"Charge to at least 40 percent before the reboot: {battery}")

    print(f"source_boot_id={initial_boot}\nimage_sha256={checksum}", flush=True)
    original_ports = set(glob.glob("/dev/cu.usbmodem*"))
    problem = None
    probe_boot = None
    try:
        if not args.from_fastboot:
            result = call("adb", serial, "reboot", "bootloader")
            if result.returncode or not wait_for(lambda: fastboot_present(serial), 45):
                raise RuntimeError("Bootloader transport did not appear")
            verify_fastboot(serial)
        print("fastboot_product=marble|slot=b|unlocked=yes", flush=True)
        result = call("fastboot", serial, "boot", str(args.image.resolve()), timeout=45)
        print((result.stdout + result.stderr).strip(), flush=True)
        if result.returncode:
            raise RuntimeError("fastboot boot was rejected or timed out")
        if args.probe_id or args.native_usb_id:
            marker = read_marker(original_ports, probe_id, 100, native_usb=bool(args.native_usb_id))
            if not marker:
                problem = "temporary ramdisk marker unavailable"
            else:
                probe_boot, runtime = marker
                if args.sailfish_runtime and runtime != args.sailfish_runtime:
                    problem = f"unexpected Sailfish shell runtime: {runtime}"
        elif args.native_ecm_id or args.native_full_id:
            evidence = {} if args.require_native_ui else None
            marker = read_native_ecm(probe_id, args.native_ecm_log, 220 if args.native_full_id else 100,
                                     full=bool(args.native_full_id), evidence=evidence)
            if not marker:
                problem = ("full Sailfish RAM root marker unavailable" if args.native_full_id else
                           "native PID 1 marker unavailable over USB Ethernet")
            else:
                probe_boot, runtime = marker
                if args.sailfish_runtime and runtime != args.sailfish_runtime:
                    problem = f"unexpected Sailfish runtime: {runtime}"
                elif evidence is not None:
                    problem = native_ui_problem(evidence, args.require_native_ui)
    except RuntimeError as error:
        problem = str(error)
    finally:
        if problem:
            restore_from_fastboot(serial)

    if args.keep_native_file and not problem:
        resident = wait_for_resident_session(probe_id, probe_boot, args.keep_native_file)
        if resident:
            print(f"native_ui=ready|scope={args.require_native_ui}")
            print(resident)
            return 0
        print("temporary_boot=blocked|reason=retained session heartbeat unavailable")
        return 1

    def fresh_android_boot():
        boot = android_state(serial)
        return boot if boot and boot not in (initial_boot, probe_boot) else None

    restored_boot, recovered_fastboot = wait_for_android_restore(serial, fresh_android_boot, 160)
    expects_fastboot_recovery = bool((args.native_usb_id or args.native_ecm_id or args.native_full_id) and probe_boot)
    if recovered_fastboot and not expects_fastboot_recovery:
        problem = problem or "temporary image returned to Fastboot"
    elif not restored_boot and restore_from_fastboot(serial):
        if not expects_fastboot_recovery:
            problem = problem or "temporary image returned to Fastboot"
        print("fastboot_recovery=reboot-requested", flush=True)
        restored_boot = wait_for(fresh_android_boot, 100)
    if not restored_boot:
        print(f"temporary_boot=blocked|reason={problem or 'LineageOS did not return'}|lineage_restored=no")
        return 1
    print(f"lineage_boot_id={restored_boot}|slot=b|boot_completed=1")
    try:
        if args.pstore_id and not problem:
            marker = read_pstore_marker(serial, args.pstore_id)
            if not marker:
                problem = "previous-boot Sailfish marker unavailable"
            else:
                probe_boot, runtime = marker
                if probe_boot in (initial_boot, restored_boot) or (
                    args.sailfish_runtime and runtime != args.sailfish_runtime
                ):
                    problem = "pstore record did not match the new Sailfish boot"
        elif (args.preinit_id or args.systemd_id or args.preflight_id) and not problem:
            stage = "preflight" if args.preflight_id else "systemd" if args.systemd_id else "sailfish"
            runtime = read_preinit_marker(serial, probe_id, stage)
            if not runtime:
                problem = "Sailfish witness unavailable after Android init"
            elif args.preflight_id and runtime != "passed":
                problem = f"Sailfish ramdisk preflight failed at {runtime}"
            elif args.sailfish_runtime and runtime != args.sailfish_runtime:
                problem = f"unexpected Sailfish runtime: {runtime}"
    except RuntimeError as error:
        problem = str(error)
    if problem:
        print(f"temporary_boot=blocked|reason={problem}|lineage_restored=yes")
        return 1
    mode = "stock-init-witness" if args.preinit_id else "stock-control"
    if args.probe_id:
        mode = "usb-ramdisk"
    elif args.pstore_id:
        mode = "pstore-sailfish"
    elif args.systemd_id:
        mode = "systemd-android-witness"
    elif args.preflight_id:
        mode = "systemd-android-preflight"
    elif args.native_usb_id:
        mode = "usb-native-systemd"
    elif args.native_ecm_id:
        mode = "usb-ethernet-native-systemd"
    elif args.native_full_id:
        mode = "usb-ethernet-full-sailfish-root"
    if args.require_native_ui:
        print(f"native_ui=ready|scope={args.require_native_ui}")
    print(f"temporary_boot=ready|mode={mode}|lineage_restored=yes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
