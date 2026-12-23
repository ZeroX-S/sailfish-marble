#!/usr/bin/env python3
"""Extract audited system and kernel inputs from the Marble nightly, offline."""

import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile


RELEASE = "5.10.236-xiaomi-marble"
ZIP_SHA256 = "7958ec46bd4351dfd7676f930392df449dd78ddaf081d4c921c851a1139cb9ce"
DONOR_FILES = {
    "android-rootfs.img": (
        "/var/lib/lxc/android/android-rootfs.img",
        "5cb1ab226b99229d2022dbe7ed8523db14228ddabf15790db7a64d9ceafc322c",
    ),
    f"Image-{RELEASE}": (
        f"/boot/Image-{RELEASE}",
        "44dc051ff6379cd3366182d58a1469a7c91b3d9ea78b2404d3debf75555b5601",
    ),
    f"config-{RELEASE}": (
        f"/boot/config-{RELEASE}",
        "384938a29b1e0223e53e50bf04dda979289a5ae2e5b1f8e4a77f387da81abbda",
    ),
    f"System.map-{RELEASE}": (
        f"/boot/System.map-{RELEASE}",
        "33e5f5ec6f7265860d6e35bf5433dd24f91a32c1906253f9fac789b1996b6f43",
    ),
    f"boot.img-{RELEASE}": (
        f"/boot/boot.img-{RELEASE}",
        "2a8d7469811157e815f8aab5bcec01e50cfdbc1f1e7c04ee84e08572f4188792",
    ),
}


def verify(path, digest):
    with path.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != digest:
            raise ValueError(f"SHA-256 mismatch: {path.name}")


def extract(archive, output):
    verify(archive, ZIP_SHA256)
    with tempfile.TemporaryDirectory(dir=output.parent, prefix=".marble-donor-") as workspace:
        stage = Path(workspace)
        artifacts = stage / "artifacts"
        artifacts.mkdir()
        with zipfile.ZipFile(archive) as source, source.open("data/rootfs.img") as system:
            with (stage / "droidian.img").open("wb") as image:
                shutil.copyfileobj(system, image, length=8 * 1024 * 1024)

        verified = []
        for filename, (source_path, digest) in DONOR_FILES.items():
            subprocess.run(
                ["debugfs", "-R", f"dump {source_path} artifacts/{filename}", "droidian.img"],
                cwd=stage,
                check=True,
            )
            verify(artifacts / filename, digest)
            verified.append(f"{digest}  {filename}\n")
        (artifacts / "SHA256SUMS").write_text("".join(verified), encoding="ascii")
        artifacts.rename(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("nightly_zip", type=Path)
    parser.add_argument("new_output_directory", type=Path)
    args = parser.parse_args()
    output = args.new_output_directory.absolute()
    if output.exists() or output.is_symlink():
        parser.error(f"output already exists: {output}")
    try:
        extract(args.nightly_zip, output)
    except (OSError, ValueError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        parser.exit(1, f"marble_halium_donor=blocked|reason={error}\n")
    print(f"marble_halium_donor=ready|profile=api32|kernel={RELEASE}|scope=offline-extract")


if __name__ == "__main__":
    main()
