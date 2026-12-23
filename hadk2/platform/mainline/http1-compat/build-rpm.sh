#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
payload=$(realpath -e -- "${1:?payload}")
out=$(realpath -m -- "${2:?output}")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 - "$payload" <<'PY'
from pathlib import Path
import hashlib,os,sys
p=Path(sys.argv[1]);expected={
'etc/profile.d/90-marble-soup.sh':'8ef106a5aa6a4b5bafbee0c519440d96cb4dd78167cd994dafe2d91be3de9196',
'var/lib/environment/nemo/90-marble-soup.conf':'27eddae09678e717b3c72f6e0e901d54a8f2c30783576a50a12b9c06ea3e95f9',
'usr/lib/systemd/user.conf.d/90-marble-soup.conf':'3604c0f9322ac195913427cb6dd9e50240482a4f5dfab79b53e1d702a2cdea65'}
link='usr/lib/environment.d/90-marble-soup.conf'
actual={str(f.relative_to(p)) for f in p.rglob('*') if f.is_file() or f.is_symlink()}
assert actual==set(expected)|{link}
for path,digest in expected.items():assert hashlib.sha256((p/path).read_bytes()).hexdigest()==digest
assert os.readlink(p/link)=='/var/lib/environment/nemo/90-marble-soup.conf'
print('http1_compat_boundary=pass|regular=3|symlink=1|existing_content_changes=0')
PY
cp -a "$payload" "$work/payload"
cat > "$work/compat.spec" <<'SPEC'
Name: adaptation-marble-http1-compat
Version: 0.1
Release: 1
Summary: Own the existing Marble HTTP/1 session compatibility configuration
License: MIT
BuildArch: noarch
Requires: systemd
%global __os_install_post %{nil}
%global debug_package %{nil}
%description
Bring the three byte-identical historical HTTP/1 compatibility files under
RPM ownership, and restore the standard environment.d alias for future user
sessions. No scriptlets, running-process changes, or service restarts.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%files
%config(noreplace) /etc/profile.d/90-marble-soup.sh
%config(noreplace) /var/lib/environment/nemo/90-marble-soup.conf
%config(noreplace) /usr/lib/systemd/user.conf.d/90-marble-soup.conf
/usr/lib/environment.d/90-marble-soup.conf
SPEC
rpmbuild -bb --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/compat.spec"
rpm="$work/rpmbuild/RPMS/noarch/adaptation-marble-http1-compat-0.1-1.noarch.rpm"
rpm -K --nosignature "$rpm"
mkdir -p "$out";install -m644 "$rpm" "$out/"
sha256sum "$out/$(basename "$rpm")"
