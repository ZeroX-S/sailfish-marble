#!/usr/bin/env python3
"""Resolve the physical UFS names used by the marble HADK mount units."""

import os
from pathlib import Path
import re
import sys


def main():
    slot = os.environ.get("MARBLE_HADK_SLOT", "b")
    if slot not in ("a", "b"):
        raise SystemExit("MARBLE_HADK_SLOT must be a or b")

    data = Path(__file__).with_name("marble-physical-partitions.tsv")
    partitions = dict(line.split() for line in data.read_text().splitlines() if not line.startswith("#"))
    opposite = "a" if slot == "b" else "b"
    aliases = {
        name[:-2]: node for name, node in partitions.items()
        if name.endswith(f"_{slot}") and f"{name[:-2]}_{opposite}" in partitions
    }
    aliases.update(partitions)
    by_name = re.compile(r"/dev/block/(?:bootdevice/|platform/[^\s/]+(?:/[^\s/]+)*/)?by-name/([A-Za-z0-9_.-]+)")

    for name in sys.argv[1:]:
        path = Path(name)
        original = path.read_text()
        fixed = by_name.sub(lambda match: aliases.get(match[1], match[0]), original)
        if fixed != original:
            path.write_text(fixed)


if __name__ == "__main__":
    main()
