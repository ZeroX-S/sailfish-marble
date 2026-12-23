#!/usr/bin/env python3
"""Compare Marble release inventories and stage official Sailfish UX RPMs."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import gzip
import re
import runpy
from pathlib import Path
from urllib.parse import urljoin
from xml.etree import ElementTree as ET


helpers = runpy.run_path(str(Path(__file__).resolve().parents[1] / "plan-sailfish-base-upgrade.py"))
REPO, COMMON = helpers["REPO"], helpers["COMMON"]
fetch, verify_checksum, stage_rpm = (helpers[name] for name in ("fetch", "verify_checksum", "stage_rpm"))

PHONE_UX = {
    "jolla-camera",
    "jolla-settings-networking-multisim",
    "telepathy-ring",
    "voicecall-qt5-plugin-voicecall-filter",
    "voicecall-ui-jolla",
    "qt5-qtmultimedia-plugin-mediaservice-gstcamerabin",
    "qt5-qtmultimedia-plugin-mediaservice-gstmediaplayer",
}
EXCLUDED_SEEDS = {
    "patterns-sailfish-customer-content-default",
    # The toggle requires the device's actual sailfish-flashlight-provider.
    "jolla-settings-system-flashlight",
}


def repositories(release):
    return {
        "official-base": f"https://releases.jolla.com/releases/{release}/jolla/aarch64/",
        "official-apps": f"https://releases.jolla.com/jolla-apps/{release}/aarch64/",
    }


def load_repo(output, label, base_url, download_metadata=False):
    directory = output / "repos" / label
    repomd = directory / "repodata" / "repomd.xml"
    if download_metadata and not repomd.exists():
        repomd.parent.mkdir(parents=True, exist_ok=True)
        repomd.write_bytes(fetch(urljoin(base_url, "repodata/repomd.xml")))
    primary = None
    for datum in ET.fromstring(repomd.read_bytes()).findall(f"{REPO}data"):
        if datum.get("type") not in {"primary", "filelists", "other"}:
            continue
        href = datum.find(f"{REPO}location").get("href")
        if not href.startswith("repodata/") or Path(href).parent != Path("repodata"):
            raise ValueError(f"Unexpected official metadata path: {href}")
        path = directory / href
        data = path.read_bytes() if path.exists() else fetch(urljoin(base_url, href))
        verify_checksum(data, datum.find(f"{REPO}checksum"), href)
        if not path.exists():
            path.write_bytes(data)
        if datum.get("type") == "primary":
            primary = gzip.decompress(data)
            verify_checksum(primary, datum.find(f"{REPO}open-checksum"), href)
    if primary is None:
        raise ValueError(f"No official primary metadata in {label}")

    packages = {}
    for package in ET.fromstring(primary):
        name = package.findtext(f"{COMMON}name")
        arch = package.findtext(f"{COMMON}arch")
        if arch not in {"noarch", "aarch64"}:
            continue
        version = package.find(f"{COMMON}version").attrib
        edition = f"{version['ver']}-{version['rel']}"
        if version["epoch"] != "0":
            edition = f"{version['epoch']}:{edition}"
        checksum = package.find(f"{COMMON}checksum")
        if checksum.get("type") != "sha256":
            raise ValueError(f"Official RPM lacks SHA-256: {name}")
        path = package.find(f"{COMMON}location").get("href")
        packages[name, arch, edition] = (checksum.text, urljoin(base_url, path))
    return packages


def prepare(args):
    repos = {
        label: load_repo(args.output, label, url, download_metadata=True)
        for label, url in repositories(args.release).items()
    }
    installed = {row.split("\t")[0] for row in args.installed.read_text().splitlines()}
    v9 = {rpm.rsplit(".", 1)[0].rsplit("-", 2)[0]: rpm for rpm in args.v9_manifest.read_text().splitlines()}
    ux = set(args.v9_ux_names.read_text().splitlines())
    missing = v9.keys() - installed
    providers = {label: {key[0] for key in repo} for label, repo in repos.items()}
    inventory = []
    for name in sorted(missing):
        official = ",".join(label for label, names in providers.items() if name in names)
        classification = "published-base-or-apps" if official else "outside-base-and-apps"
        inventory.append("\t".join((name, v9[name], classification, official, "ux" if name in ux else "other")))
    seeds = ((ux | PHONE_UX) & missing) - EXCLUDED_SEEDS
    absent = seeds - set.union(*providers.values())
    if absent:
        raise ValueError(f"Requested UX RPMs missing from official indexes: {sorted(absent)}")
    (args.output / "v9-only.tsv").write_text("\n".join(inventory) + "\n")
    (args.output / "userland-seeds.txt").write_text("\n".join(sorted(seeds)) + "\n")
    print(f"marble_userland_inventory=ready|baseline_v9={len(v9)}|candidate={len(installed)}"
          f"|v9_only={len(missing)}|candidate_only={len(installed - v9.keys())}|seeds={len(seeds)}")


def stage(args):
    repos = {label: load_repo(args.output, label, url) for label, url in repositories(args.release).items()}
    plan = ET.parse(args.solver_plan).getroot().find(".//install-summary")
    if plan is None or any(len(item) and item.tag != "to-install" for item in plan):
        raise ValueError("Expected an install-only solver transaction")
    choices = plan.findall("./to-install/solvable")
    if not choices:
        raise ValueError("No install choices in solver output")
    installed = {row.split("\t")[0] for row in args.installed.read_text().splitlines()}
    selected = set()
    plan_rows = []
    for package in choices:
        name, arch, edition, label = (package.get(key) for key in ("name", "arch", "edition", "repository"))
        if package.get("type") != "package" or label not in repos or name in installed | selected:
            raise ValueError(f"Unexpected solver choice: {package.attrib}")
        if name.startswith(("adaptation-", "droid-", "marble-", "libhybris", "mesa-")):
            raise ValueError(f"Solver selected protected adaptation or graphics package: {name}")
        selected.add(name)
        digest, url = repos[label][name, arch, edition]
        plan_rows.append((name, arch, edition, label, digest, url))
    required = set((args.output / "userland-seeds.txt").read_text().splitlines())
    if not required <= selected:
        raise ValueError(f"Missing requested UX packages: {sorted(required - selected)}")

    directory = args.output / "rpms"
    directory.mkdir(exist_ok=True)
    with ThreadPoolExecutor(max_workers=8) as pool:
        checksums = list(pool.map(lambda row: stage_rpm(directory, row[-2:]), plan_rows))
    (args.output / "userland-transaction.tsv").write_text("\n".join("\t".join(row) for row in sorted(plan_rows)) + "\n")
    (args.output / "SHA256SUMS.userland-rpms").write_text("\n".join(sorted(checksums)) + "\n")
    print(f"marble_userland_payload=ready|release={args.release}|rpms={len(selected)}|changes=install-only")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("release")
    parser.add_argument("installed", type=Path, help="Candidate NAME/ARCH/EPOCHNUM/VERSION/RELEASE TSV")
    parser.add_argument("output", type=Path)
    steps = parser.add_subparsers(dest="stage", required=True)
    planning = steps.add_parser("prepare")
    planning.add_argument("v9_manifest", type=Path)
    planning.add_argument("v9_ux_names", type=Path)
    downloading = steps.add_parser("download")
    downloading.add_argument("solver_plan", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){3}", args.release):
        parser.error("Invalid Sailfish release")
    if args.stage == "prepare":
        prepare(args)
    else:
        stage(args)


if __name__ == "__main__":
    main()
