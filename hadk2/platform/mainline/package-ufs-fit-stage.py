#!/usr/bin/env python3
"""Package a checked UFS capsule for the existing bounded USB transfer."""

import argparse
import hashlib
from pathlib import Path
import tarfile

from repack_marble_fit import HERE, load


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("capsule", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    validator = load(HERE / "prepare-ufs-fit-capsule.py")
    validator.validate(args.capsule)
    helper = HERE / "stage-ufs-fit-on-v9.py"
    with args.output.open("xb") as stream:
        with tarfile.open(fileobj=stream, mode="w:gz") as archive:
            for path in sorted(args.capsule.iterdir()):
                if path.is_file() and not path.is_symlink():
                    archive.add(path, arcname=f"capsule/{path.name}", recursive=False)
            archive.add(helper, arcname=helper.name, recursive=False)
    with args.output.open("rb") as stream:
        checksum = hashlib.file_digest(stream, "sha256").hexdigest()
    with (args.capsule / "SHA256SUMS").open("rb") as stream:
        manifest = hashlib.file_digest(stream, "sha256").hexdigest()
    print(f"marble_ufs_stage_payload=ready|bytes={args.output.stat().st_size}|sha256={checksum}|capsule_manifest_sha256={manifest}")


if __name__ == "__main__":
    main()
