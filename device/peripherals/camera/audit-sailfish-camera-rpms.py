#!/usr/bin/env python3
"""Report exact 5.3.0.22 Jolla/common camera records without installing RPMs."""

from pathlib import Path
import gzip
import hashlib
import xml.etree.ElementTree as ET

ROOT = Path("/var/lib/marble-hadk/build-camera-suspend/package-audit")
NS = {
    "repo": "http://linux.duke.edu/metadata/repo",
    "common": "http://linux.duke.edu/metadata/common",
    "rpm": "http://linux.duke.edu/metadata/rpm",
}
WANTED = {
    "jolla-camera",
    "gstreamer1.0-droid",
    "droidmedia",
    "droidmedia-devel",
    "droidmedia-flashlight",
}


def packages(alias):
    directory = ROOT / alias
    repomd = ET.parse(directory / "repomd.xml").getroot()
    record = next(
        node for node in repomd.findall("repo:data", NS)
        if node.attrib.get("type") == "primary"
    )
    digest = record.findtext("repo:checksum", namespaces=NS)
    href = record.find("repo:location", NS).attrib["href"]
    primary = directory / "primary.xml.gz"
    actual = hashlib.sha256(primary.read_bytes()).hexdigest()
    if digest != actual:
        raise ValueError(f"{alias} primary metadata checksum mismatch")
    root = ET.parse(gzip.open(primary, "rb")).getroot()
    result = []
    for package in root.findall("common:package", NS):
        name = package.findtext("common:name", default="", namespaces=NS)
        if name not in WANTED:
            continue
        version = package.find("common:version", NS)
        size = package.find("common:size", NS)
        location = package.find("common:location", NS)
        checksum = package.find("common:checksum", NS)
        requires = []
        for req in package.findall("common:format/rpm:requires/rpm:entry", NS):
            req_name = req.attrib.get("name", "")
            if (
                req_name.startswith("lib")
                or req_name in WANTED
                or "gstreamer" in req_name
                or req_name.startswith(("qt5-qtmultimedia", "libQt5"))
            ):
                parts = [req_name]
                if req.attrib.get("flags"):
                    parts.append(req.attrib["flags"])
                if req.attrib.get("ver"):
                    parts.append(req.attrib["ver"])
                requires.append(" ".join(parts))
        result.append(
            {
                "name": name,
                "arch": package.findtext("common:arch", default="", namespaces=NS),
                "nevra": f"{version.attrib.get('ver')}-{version.attrib.get('rel')}",
                "package_bytes": size.attrib.get("package", ""),
                "href": location.attrib.get("href", ""),
                "sha256": checksum.text,
                "requires": sorted(set(requires)),
            }
        )
    return digest, href, result


def main():
    found = {}
    for alias in ("jolla", "common"):
        digest, href, records = packages(alias)
        print(f"repo={alias}|release=5.3.0.22|primary={href}|sha256={digest}")
        for item in records:
            found[item["name"]] = (alias, item)
            print(
                f"rpm={item['name']}|nevra={item['nevra']}.{item['arch']}|"
                f"package_bytes={item['package_bytes']}|sha256={item['sha256']}|"
                f"href={item['href']}"
            )
            for requirement in item["requires"]:
                print(f"  requires={requirement}")
    if "jolla-camera" not in found:
        raise ValueError("jolla-camera missing from 5.3.0.22 Jolla repository")
    if "gstreamer1.0-droid" not in found:
        raise ValueError("gstreamer1.0-droid missing from 5.3.0.22 common repository")
    if "droidmedia" not in found:
        print("rpm=droidmedia|availability=absent-from-jolla-and-common-primary-indexes")
    print(
        "runtime=not-installed-in-sailfish-5.3-fixture|"
        "graphics_packages=not-installed-or-solved"
    )


if __name__ == "__main__":
    main()
