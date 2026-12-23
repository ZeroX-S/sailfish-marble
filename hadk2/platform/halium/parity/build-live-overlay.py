#!/usr/bin/env python3
"""Prepare a checked peripheral bundle for an already booted Marble RAM root."""

import argparse
import hashlib
from pathlib import Path, PurePosixPath
import tarfile
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path, help="directory from build-profiles.py")
    parser.add_argument("output", type=Path, help="new live overlay .tar.gz")
    args = parser.parse_args()

    source = args.bundle / "overlay.tar.gz"
    if args.output.resolve() == source.resolve():
        parser.error("output must differ from the source overlay")
    with source.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if (args.bundle / "SHA256SUMS").read_text() != f"{digest}  overlay.tar.gz\n":
        parser.error("source overlay does not match its SHA256SUMS")

    with tempfile.TemporaryDirectory(dir=args.output.parent) as scratch:
        archive = Path(scratch) / args.output.name
        with tarfile.open(source, "r:gz") as original, tarfile.open(archive, "w:gz") as live:
            for member in original:
                path = PurePosixPath(member.name)
                if path.is_absolute() or ".." in path.parts:
                    parser.error(f"invalid overlay path: {member.name}")
                if any(part.startswith("._") or part == ".DS_Store" for part in path.parts):
                    parser.error(f"unexpected macOS metadata: {member.name}")
                # The boot archive owns the module index and existing directory modes.
                if member.isdir() or path.parts[:2] == ("lib", "modules"):
                    continue
                if not (member.isfile() or member.issym()):
                    parser.error(f"unsupported overlay entry: {member.name}")
                if (member.uid, member.gid) != (0, 0):
                    parser.error(f"expected a root-owned overlay entry: {member.name}")
                if member.isfile():
                    with original.extractfile(member) as payload:
                        live.addfile(member, payload)
                else:
                    live.addfile(member)
        with archive.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        archive.replace(args.output)
    print(f"{digest}  {args.output}")


if __name__ == "__main__":
    main()
