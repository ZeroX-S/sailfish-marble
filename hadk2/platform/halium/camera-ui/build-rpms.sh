#!/bin/bash
export COPYFILE_DISABLE=1
# Run in the Linux packaging VM. Input is the verified original owned-file snapshot.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
snapshot=$(realpath -e -- "${1:?snapshot directory with base-payload.tar.gz and base-*.txt}")
out=$(realpath -m -- "${2:?output directory}")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/base-root" "$work/payload" "$work/specs"
for name in files dump requires provides scripts header; do
    cp -- "$snapshot/base-$name.txt" "$work/base-$name.txt"
done
printf '%s  %s\n' 01f05441a58631612a167907336723f51113ad07ea807f25433c91a65a729733 "$snapshot/base-payload.tar.gz" | sha256sum -c --strict
python3 - "$snapshot/base-payload.tar.gz" "$work" <<'PY'
import sys,tarfile
from pathlib import Path
archive,root=Path(sys.argv[1]),Path(sys.argv[2])
expected={line.split('|')[0].lstrip('/') for line in (root/'base-files.txt').read_text().splitlines()}
with tarfile.open(archive) as tar:
    members=tar.getmembers()
    assert len(members)==len(expected)==65
    assert {item.name.rstrip('/') for item in members}==expected
    assert all(item.isfile() or item.isdir() for item in members)
    assert all(not item.name.startswith('/') and '..' not in Path(item.name).parts for item in members)
    tar.extractall(root/'base-root')
PY
cp -a "$work/base-root/." "$work/payload/"
python3 "$here/apply-unified-zoom.py" "$work/payload"
python3 "$here/apply-touch-focus.py" "$work/payload"
python3 "$here/make-package-spec.py" "$work" "$work/specs"
for variant in rollback unified; do
    rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild-$variant" --define "_sourcedir $work" "$work/specs/$variant.spec"
done
mkdir -p -- "$out"
for variant in rollback unified; do
    case "$variant" in rollback) release=1.13.1.jolla;; unified) release=1.13.1.jolla.marble4;; esac
    rpm="$work/rpmbuild-$variant/RPMS/aarch64/jolla-camera-1.3.19-$release.aarch64.rpm"
    rpm -K --nosignature "$rpm"
    rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
    sha256sum "$rpm"
    install -m644 -- "$rpm" "$out/"
done
