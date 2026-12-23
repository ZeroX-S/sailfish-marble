#!/usr/bin/env python3
"""Stage checksummed replacements for the installed official Sailfish RPMs."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import gzip
import hashlib
from pathlib import Path
import re
from urllib.parse import urljoin
from urllib.request import urlopen
from xml.etree import ElementTree as ET


REPO = "{http://linux.duke.edu/metadata/repo}"
COMMON = "{http://linux.duke.edu/metadata/common}"
CHANNELS = {
    "jolla": "jolla/aarch64",
    "adaptation": "jolla-hw/adaptation-common/aarch64",
}


def fetch(url):
    with urlopen(url, timeout=60) as response:
        return response.read()


def verify_checksum(payload, checksum, description):
    if checksum.get("type") != "sha256" or hashlib.sha256(payload).hexdigest() != checksum.text:
        raise ValueError(f"Invalid SHA-256 for {description}")


def index_packages(work, release):
    packages = {}
    for channel, path in CHANNELS.items():
        url = f"https://releases.jolla.com/releases/{release}/{path}/"
        cache = work / "metadata" / f"{release}-{channel}"
        cache.mkdir(parents=True, exist_ok=True)
        repomd = cache / "repomd.xml"
        primary = cache / "primary.xml.gz"
        if not repomd.exists():
            repomd.write_bytes(fetch(urljoin(url, "repodata/repomd.xml")))
        entry = ET.fromstring(repomd.read_bytes()).find(f"{REPO}data[@type='primary']")
        href = entry.find(f"{REPO}location").get("href")
        compressed = primary.read_bytes() if primary.exists() else fetch(urljoin(url, href))
        verify_checksum(compressed, entry.find(f"{REPO}checksum"), href)
        raw = gzip.decompress(compressed)
        verify_checksum(raw, entry.find(f"{REPO}open-checksum"), href)
        if not primary.exists():
            primary.write_bytes(compressed)
        for package in ET.fromstring(raw):
            name = package.findtext(f"{COMMON}name")
            arch = package.findtext(f"{COMMON}arch")
            version = package.find(f"{COMMON}version").attrib
            evr = tuple(version[attr] for attr in ("epoch", "ver", "rel"))
            checksum = package.find(f"{COMMON}checksum")
            if checksum.get("type") != "sha256":
                raise ValueError(f"Invalid RPM checksum type for {name}")
            href = package.find(f"{COMMON}location").get("href")
            values = packages.setdefault((name, arch), {})
            existing = values.setdefault(evr, (checksum.text, urljoin(url, href)))
            if existing[0] != checksum.text:
                raise ValueError(f"Conflicting RPMs for {name}.{arch} {evr}")
    return packages


def stage_rpm(directory, replacement):
    digest, url = replacement
    name = url.rsplit("/", 1)[1]
    path = directory / name
    data = path.read_bytes() if path.exists() else fetch(url)
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"Invalid SHA-256 for {url}")
    if not path.exists():
        partial = path.with_suffix(".part")
        partial.write_bytes(data)
        partial.replace(path)
    return digest + "  " + name


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("installed", type=Path, help="RPM NAME/ARCH/EPOCHNUM/VERSION/RELEASE TSV")
    parser.add_argument("source_release")
    parser.add_argument("target_release")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    for release in (args.source_release, args.target_release):
        if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){3}", release):
            parser.error(f"Invalid release {release}")

    source = index_packages(args.output, args.source_release)
    target = index_packages(args.output, args.target_release)
    installed = []
    expected = []
    retained = []
    upgrades = []
    ledger = []
    for line in args.installed.read_text().splitlines():
        name, arch, *evr_fields = line.split("\t")
        evr = tuple(evr_fields)
        key = (name, arch)
        installed.append(line)
        if evr not in source.get(key, {}):
            retained.append(line)
        elif evr in target.get(key, {}):
            if source[key][evr][0] != target[key][evr][0]:
                raise ValueError(f"Official RPM digest changed without a version change: {name}.{arch} {evr}")
        else:
            candidates = target.get(key, {})
            if len(candidates) != 1:
                raise ValueError(f"Expected one official replacement for {name}.{arch}: {candidates}")
            replacement_evr, replacement = next(iter(candidates.items()))
            upgrades.append(replacement)
            ledger.append("\t".join((name, arch, *evr, *replacement_evr, *replacement)))
            evr = replacement_evr
        expected.append("\t".join((name, arch, *evr)))
    if not upgrades:
        raise ValueError("No official replacements")

    directory = args.output / "rpms"
    directory.mkdir(exist_ok=True)
    with ThreadPoolExecutor(max_workers=8) as pool:
        checksums = list(pool.map(lambda replacement: stage_rpm(directory, replacement), upgrades))
    (args.output / "SHA256SUMS.rpms").write_text("\n".join(sorted(checksums)) + "\n")
    (args.output / "baseline-installed.tsv").write_text("\n".join(sorted(installed)) + "\n")
    (args.output / "expected-installed.tsv").write_text("\n".join(sorted(expected)) + "\n")
    (args.output / "retained-external.tsv").write_text("\n".join(sorted(retained)) + "\n")
    (args.output / "upgrade-plan.tsv").write_text("\n".join(ledger) + "\n")
    print(f"sailfish_upgrade_plan=ready|source={args.source_release}|target={args.target_release}"
          f"|installed={len(installed)}|replacements={len(upgrades)}|retained_external={len(retained)}")


if __name__ == "__main__":
    main()
