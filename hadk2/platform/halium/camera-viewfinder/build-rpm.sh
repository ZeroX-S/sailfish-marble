#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
base=$(realpath "${1:?base 56.9.4 RPM}")
plugin=$(realpath "${2:?compiled plugin}")
out=$(realpath -m "${3:?output}")
printf '%s  %s\n' 9b11fcdb1a03e16c58f7226eb58f6e8f9590970279d288264041a234a3e749e3 "$base" | sha256sum -c --strict
printf '%s  %s\n' a636937cca266d4b23ca04026fa167b8863033570624927392ab3e2b19853e97 "$plugin" | sha256sum -c --strict
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/payload"
rpm2cpio "$base" | (cd "$work/payload"; cpio -idm --quiet)
install -m755 "$plugin" "$work/payload/usr/lib64/qt5/plugins/video/declarativevideobackend/libgstmarblevideobackend.so"
cat > "$work/viewfinder.spec" <<'SPEC'
Name: adaptation-marble-halium-camera-viewfinder
Version: 0.1
Release: 56.9.7
Summary: Marble NV21 Camera viewfinder
License: LGPL-2.1
BuildArch: aarch64
Requires: adaptation-marble-halium-camera >= 0.1-56.5
Requires: dconf
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none

%description
Present the real NV21 camera streams with generation validation and bounded
GPU frame retention while the next camera starts, followed by a short crossfade.

%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/

%post
dconf update || :

%postun
dconf update || :

%files
/etc/dconf/db/vendor.d/91-marble-camera-labels
/usr/lib64/qt5/plugins/video/declarativevideobackend/libgstmarblevideobackend.so
SPEC
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/viewfinder.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-halium-camera-viewfinder-0.1-56.9.7.aarch64.rpm"
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
install -Dm644 "$rpm" "$out/${rpm##*/}"
