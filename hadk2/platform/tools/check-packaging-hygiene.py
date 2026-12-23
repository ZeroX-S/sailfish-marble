#!/usr/bin/env python3
"""Reject host ownership and Finder metadata in RPMs and tar archives."""

import argparse
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
import tarfile

SHARED = {
    "/", "/usr", "/usr/lib", "/usr/lib/systemd", "/usr/lib/systemd/system",
    "/usr/libexec", "/usr/share", "/usr/share/licenses",
}


def metadata(path):
    name = PurePosixPath(path).name
    return name.startswith("._") or name == ".DS_Store"


def bad_ids(uid, gid):
    return uid == 501 or gid in (20, 50)


def package_path(path):
    parts = PurePosixPath("/" + path.lstrip("/")).parts
    if ".." in parts:
        raise ValueError(f"parent reference in RPM pathname {path!r}")
    return "/" + "/".join(parts[1:])


def read_exact(stream, size):
    data = stream.read(size)
    if len(data) != size:
        raise ValueError("truncated cpio payload")
    return data


def cpio_entries(stream):
    while True:
        header = read_exact(stream, 110)
        if not re.fullmatch(rb"07070[12][0-9a-fA-F]{104}", header):
            raise ValueError("invalid newc header")
        fields = [int(header[i:i + 8], 16) for i in range(6, 110, 8)]
        uid, gid, size, namesize = fields[2], fields[3], fields[6], fields[11]
        if not 2 <= namesize <= 1048576:
            raise ValueError("invalid newc pathname length")
        name = read_exact(stream, namesize)
        if not name.endswith(b"\0") or b"\0" in name[:-1]:
            raise ValueError("invalid newc pathname terminator")
        read_exact(stream, (-(110 + namesize)) % 4)
        if name == b"TRAILER!!!\0":
            if size or any(any(chunk) for chunk in iter(lambda: stream.read(65536), b"")):
                raise ValueError("extra data after cpio trailer")
            return
        yield name[:-1].decode("utf-8", errors="surrogateescape"), uid, gid
        remaining = size + (-size % 4)
        while remaining:
            length = min(remaining, 65536)
            read_exact(stream, length)
            remaining -= length


def rpm_errors(path):
    fmt = r"%{NAME}\n[%{FILENAMES}\t%{FILEUSERNAME}\t%{FILEGROUPNAME}\n]"
    query = subprocess.run(["rpm", "-qp", "--qf", fmt, path], check=True,
                           stdout=subprocess.PIPE, text=True)
    name, *rows = query.stdout.splitlines()
    if not name or name == "(none)":
        raise ValueError("missing RPM name")
    adaptation = name.startswith("adaptation-marble-")
    for row in rows:
        entry, user, group = row.split("\t")
        if (metadata(entry) or {user, group} & {"zerox", "staff"}
                or (adaptation and ((user, group) != ("root", "root")
                                    or package_path(entry) in SHARED))):
            yield f"RPM header {entry!r} ({user}:{group})"
    with subprocess.Popen(["rpm2cpio", path], stdout=subprocess.PIPE) as payload:
        try:
            for entry, uid, gid in cpio_entries(payload.stdout):
                if (metadata(entry) or bad_ids(uid, gid)
                        or (adaptation and ((uid, gid) != (0, 0)
                                            or package_path(entry) in SHARED))):
                    yield f"cpio payload {entry!r} ({uid}:{gid})"
        except BaseException:
            payload.kill()
            raise
        if payload.wait():
            raise ValueError("rpm2cpio failed")


def tar_errors(path):
    with tarfile.open(path, "r|*") as archive:
        for entry in archive:
            if metadata(entry.name) or bad_ids(entry.uid, entry.gid):
                yield f"tar member {entry.name!r} ({entry.uid}:{entry.gid})"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", nargs="+", type=Path)
    args = parser.parse_args()
    passed = errors = 0
    for item in args.inputs:
        paths = sorted(item.glob("*.rpm")) if item.is_dir() else [item]
        if not paths:
            print(f"FAIL {item}: no RPMs", file=sys.stderr)
            errors += 1
        for path in paths:
            previous = errors
            try:
                if not path.is_file():
                    raise ValueError("not a regular file")
                if path.suffix == ".rpm":
                    findings = rpm_errors(path.absolute())
                elif re.search(r"\.tar(?:\..+)?$", path.name):
                    findings = tar_errors(path)
                else:
                    raise ValueError("expected an RPM or .tar archive")
                for finding in findings:
                    print(f"FAIL {path}: {finding}", file=sys.stderr)
                    errors += 1
            except (OSError, EOFError, ValueError, tarfile.TarError,
                    subprocess.SubprocessError) as error:
                print(f"FAIL {path}: {error}", file=sys.stderr)
                errors += 1
            if previous == errors:
                passed += 1
                print(f"PASS {path}")
    print(f"packaging_hygiene|passed={passed}|errors={errors}")
    return int(errors != 0)


if __name__ == "__main__":
    sys.exit(main())
