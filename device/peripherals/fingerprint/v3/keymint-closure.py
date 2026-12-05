"""Add the stock KeyMint service's DT_NEEDED closure to existing OTA pins."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("ota", type=Path)
parser.add_argument("previous", type=Path)
args = parser.parse_args()

search = ("vendor/lib64", "system/system/lib64/bootstrap",
          "system/system/lib64", "system_ext/lib64")
pins = {line.split()[1]: line.split()[0] for line in args.previous.read_text().splitlines()}
pending = ["vendor/bin/hw/android.hardware.security.keymint-service-qti"]
visited = set()
while pending:
    name = pending.pop()
    if name in visited:
        continue
    visited.add(name)
    path = args.ota / name
    if not path.is_file() or path.is_symlink():
        raise SystemExit(f"Missing regular OTA file {name}")
    if name not in pins:
        with path.open("rb") as source:
            pins[name] = hashlib.file_digest(source, "sha256").hexdigest()
    dynamic = subprocess.check_output(["readelf", "-d", path], text=True)
    for dependency in re.findall(r"\(NEEDED\).*?\[([^]]+)\]", dynamic):
        # Keep the existing system libbinder paired with system libbinder_ndk.
        folders = ("system/system/lib64",) if dependency == "libbinder.so" else search
        for folder in folders:
            candidate = f"{folder}/{dependency}"
            path = args.ota / candidate
            if path.is_file() and not path.is_symlink():
                pending.append(candidate)
                break
        else:
            raise SystemExit(f"{name} requires missing OTA library {dependency}")

for name, digest in sorted(pins.items()):
    print(f"{digest}  {name}")
