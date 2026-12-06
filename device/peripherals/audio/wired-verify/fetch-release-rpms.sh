#!/bin/bash
set -euo pipefail
base=/var/lib/marble-hadk
build=$base/build-p10-audio-wired
cd "$build"
mkdir -p rpms
index=$base/build-camera-suspend/package-audit/jolla/primary.xml.gz
printf '%s  %s\n' b8f3a9aef77f1d254f64ce8c97b2686e10175300acf334989515349c5e0c7e4d "$index" | sha256sum -c - >&2
python3 - "$index" "$@" <<'PY' > rpm-list
import gzip
import sys
import xml.etree.ElementTree as ET

index, *names = sys.argv[1:]
wanted = set(names)
ns = {"m": "http://linux.duke.edu/metadata/common"}
with gzip.open(index) as xml:
    for package in ET.parse(xml).getroot():
        name = package.findtext("m:name", namespaces=ns)
        arch = package.findtext("m:arch", namespaces=ns)
        if name in wanted and arch in ("aarch64", "noarch"):
            print(package.findtext("m:checksum", namespaces=ns), package.find("m:location", ns).get("href"))
            wanted.remove(name)
if wanted:
    sys.exit(f"Release metadata missing: {sorted(wanted)}")
PY
while read -r hash path; do
    file=rpms/${path##*/}
    if [ ! -f "$file" ]; then
        curl --max-time 90 --retry 2 -fsSL "https://releases.jolla.com/releases/5.3.0.22/jolla/aarch64/$path" -o "$file.part"
        mv "$file.part" "$file"
    fi
    printf '%s  %s\n' "$hash" "$file" | sha256sum -c -
done < rpm-list
