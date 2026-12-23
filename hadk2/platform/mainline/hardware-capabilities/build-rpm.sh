#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
out=$(realpath -m -- "${1:?output directory}")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
install -Dm644 "$here/91-marble-core-hw-settings.ini" "$work/payload/usr/share/csd/settings.d/91-marble-core-hw-settings.ini"
cat > "$work/capability.spec" <<'SPEC'
Name: adaptation-marble-hardware-capabilities
Version: 0.1
Release: 1
Summary: Restore the verified Marble fingerprint and physical key declarations
License: MIT
BuildArch: noarch
Requires: adaptation-marble-halium-fingerprint = 0.1-56.8
Requires: adaptation-marble-halium-official-std = 0.1-19
Requires: ssu-sysinfo
%global __os_install_post %{nil}
%global debug_package %{nil}
%description
Restore V9's Fingerprint=1, Key=1, volume up/down and power-key declarations
in a separate additive CSD fragment. Do not change backend services, send
key events, enroll templates, or set PINs.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%files
/usr/share/csd/settings.d/91-marble-core-hw-settings.ini
SPEC
rpmbuild -bb --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/capability.spec"
rpm="$work/rpmbuild/RPMS/noarch/adaptation-marble-hardware-capabilities-0.1-1.noarch.rpm"
rpm -K --nosignature "$rpm"
mkdir -p "$out";install -m644 "$rpm" "$out/"
sha256sum "$out/$(basename "$rpm")"
