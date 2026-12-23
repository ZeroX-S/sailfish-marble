#!/usr/bin/env python3
"""Analyze a pair of fixed-scheduling Marble acoustic captures."""

import argparse
import array
import cmath
import json
import math
from pathlib import Path
import re
import sys


RATE = 48_000
WINDOW = RATE // 10
STEREO_BYTES = RATE * 3 * 4
FREQUENCIES = (1103, 1571)
ARMS = ("stock-startup", "detector-reload")
PHASES = ("silence", "tone")
PCM_NODES = ("pcm0p", "pcm2c")
BOOT_PATTERN = r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}"


def measure(raw):
    frames = array.array("h")
    frames.frombytes(raw)
    if sys.byteorder != "little":
        frames.byteswap()
    channels = (frames[::2], frames[1::2])
    tones = {}
    for frequency in FREQUENCIES:
        coefficients = [
            tuple(
                cmath.exp(2j * math.pi * (frequency + delta) * sample / RATE)
                for sample in range(WINDOW)
            )
            for delta in (0, -31, -17, 19, 33)
        ]
        windows = []
        for channel, samples in enumerate(channels):
            for offset in range(0, len(samples), WINDOW):
                chunk = samples[offset : offset + WINDOW]
                magnitudes = [
                    abs(sum(value * weight for value, weight in zip(chunk, weights))) / WINDOW
                    for weights in coefficients
                ]
                windows.append((magnitudes[0], sum(magnitudes[1:]) / 4, offset // WINDOW, channel))
        tones[str(frequency)] = max(windows)
    return {"frames": len(frames) // 2, "peak": max(map(abs, frames)), "tones": tones}


def acoustic_verdict(silence, tone):
    first, second = (tone["tones"][str(frequency)][2] for frequency in FREQUENCIES)
    metrics = {}
    for frequency in map(str, FREQUENCIES):
        signal, adjacent, block, channel = tone["tones"][frequency]
        quiet = silence["tones"][frequency][0]
        metrics[frequency] = {
            "signal": signal, "quiet": quiet, "adjacent": adjacent,
            "ratio": signal / max(0.05, quiet, adjacent),
            "time_ms": block * 100, "channel": channel,
        }
    passed = (
        silence["frames"] == tone["frames"] == RATE * 3
        and 2 <= first < second <= 22
        and 2 <= second - first <= 8
        and all(item["signal"] > 1.0 and item["ratio"] > 6.0 for item in metrics.values())
    )
    return ("two-tone-detected" if passed else "tone-unverified"), metrics


def capture(arm, boot_id):
    if not re.fullmatch(BOOT_PATTERN, boot_id):
        raise ValueError("invalid boot ID")
    raw = sys.stdin.buffer.read(STEREO_BYTES * 2 + 1)
    if len(raw) != STEREO_BYTES * 2:
        raise ValueError(f"expected {STEREO_BYTES * 2} raw PCM bytes, received {len(raw)}")
    silence = measure(raw[:STEREO_BYTES])
    tone = measure(raw[STEREO_BYTES:])
    print(json.dumps({"arm": arm, "boot_id": boot_id, "silence": silence, "tone": tone}, indent=2))


def log_value(log, pattern):
    values = re.findall(pattern, log, re.MULTILINE)
    if len(values) != 1:
        raise ValueError(f"expected one runtime log match for {pattern}")
    return values[0]


def inspect_run(log_path, capture_path, arm):
    log = log_path.read_text()
    samples = json.loads(capture_path.read_text())
    boot_id, config = log_value(log, rf"^marble_pulse_reprobe_arm={arm}\|boot_id=({BOOT_PATTERN})\|stock_config=([a-f0-9]{{64}})$")
    if samples["arm"] != arm or samples["boot_id"] != boot_id:
        raise ValueError(f"{arm} spectrum belongs to a different run")
    log_value(log, r"^marble_pulse_reprobe_restore\|run_exit=0\|restore_exit=0$")
    kernel = log_value(log, r"^marble_pulse_reprobe_kernel=(.+)$")
    before, before_args = log_value(log, r"^marble_pulse_reprobe_card_before\|id=(\d+)\|args=(.+)$")
    after, after_args = log_value(log, r"^marble_pulse_reprobe_card_after\|id=(\d+)\|args=(.+)$")
    if before_args != after_args or re.findall(r"\btsched=\S+", before_args) != ["tsched=yes"]:
        raise ValueError(f"{arm} changed card arguments or scheduling")
    if (before == after) != (arm == "stock-startup"):
        raise ValueError(f"{arm} card module did not follow the assigned sequence")
    route = tuple(
        log_value(log, rf"^marble_pulse_reprobe_route={re.escape(name)}\|(.+)$")
        for name in (
            "alsa_output.platform-sound.HiFi__Speaker__sink",
            "alsa_input.platform-sound.HiFi__Mic__source",
        )
    )
    pcm_formats = []
    for phase in PHASES:
        log_value(log, rf"^marble_pulse_reprobe_sample={phase}\|playback_exit=0\|capture_exit=0$")
        for node in PCM_NODES:
            pointers = []
            for snapshot in (1, 2):
                pcm = log_value(
                    log, rf"^marble_pulse_reprobe_pcm={phase}\|node=/proc/asound/card0/{node}/sub0\|snapshot={snapshot}\n"
                    rf"((?:(?!marble_pulse_reprobe).+\n)+)",
                )
                log_value(pcm, r"^state: RUNNING$")
                log_value(pcm, r"^format: S16_LE$")
                log_value(pcm, r"^channels: 2$")
                log_value(pcm, r"^rate: 48000(?: \(48000/1\))?$")
                pointers.append(int(log_value(pcm, r"^hw_ptr\s*:\s*(\d+)$")))
                pcm_formats.append((
                    log_value(pcm, r"^period_size: (\d+)$"),
                    log_value(pcm, r"^buffer_size: (\d+)$"),
                ))
            if pointers[0] >= pointers[1]:
                raise ValueError(f"{arm} {phase} {node} hardware pointer did not advance")
    if any(samples[phase]["frames"] != RATE * 3 for phase in PHASES):
        raise ValueError(f"{arm} capture is missing frames")
    verdict, metrics = acoustic_verdict(samples["silence"], samples["tone"])
    return (
        (config, kernel, before_args, route),
        {"boot_id": boot_id, "acoustic": verdict, "tones": metrics, "pcm_period_and_buffer": pcm_formats},
    )


def compare(startup_log, startup_capture, reload_log, reload_capture):
    startup_invariants, startup = inspect_run(startup_log, startup_capture, ARMS[0])
    reload_invariants, reload = inspect_run(reload_log, reload_capture, ARMS[1])
    if startup["boot_id"] == reload["boot_id"]:
        raise ValueError("the two arms require distinct fresh boots")
    if startup_invariants != reload_invariants:
        raise ValueError("kernel, stock config, card arguments or route levels differ between arms")
    outcomes = {
        ("two-tone-detected", "two-tone-detected"): "passed-in-both-arms",
        ("tone-unverified", "two-tone-detected"): "detected-only-after-reload",
        ("two-tone-detected", "tone-unverified"): "detected-only-at-startup",
        ("tone-unverified", "tone-unverified"): "unverified-in-both-arms",
    }
    print(json.dumps({
        "comparison": outcomes[startup["acoustic"], reload["acoustic"]],
        "tsched": "yes",
        ARMS[0]: startup,
        ARMS[1]: reload,
    }, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    capture_parser = commands.add_parser("capture", help="read both consecutive PCM samples from stdin")
    capture_parser.add_argument("arm", choices=ARMS)
    capture_parser.add_argument("boot_id")
    verify_parser = commands.add_parser("verify", help="validate and report one completed arm")
    verify_parser.add_argument("arm", choices=ARMS)
    verify_parser.add_argument("log", type=Path)
    verify_parser.add_argument("capture", type=Path)
    compare_parser = commands.add_parser("compare", help="verify both arm logs and compare acoustic results")
    for name in ("startup_log", "startup_capture", "reload_log", "reload_capture"):
        compare_parser.add_argument(name, type=Path)
    args = parser.parse_args()
    try:
        if args.command == "capture":
            capture(args.arm, args.boot_id)
        elif args.command == "verify":
            _, arm = inspect_run(args.log, args.capture, args.arm)
            print(json.dumps({"arm": args.arm, "tsched": "yes", **arm}, indent=2))
        else:
            compare(args.startup_log, args.startup_capture, args.reload_log, args.reload_capture)
    except (OSError, KeyError, TypeError, ValueError) as error:
        parser.exit(2, f"marble_pulse_reprobe=blocked|reason={error}\n")


if __name__ == "__main__":
    main()
