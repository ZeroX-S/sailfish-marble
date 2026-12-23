#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
cd "$(dirname "$0")"
source_dir=$PWD
out=$(realpath -m "${1:?output directory}")
headers=/var/lib/marble-hadk/build-p10-camera-capture/root
release=/var/lib/marble-hadk/halium-api32/release-5.3.0.26/official-userland/resolver-root
cc -O2 -Wall -Wextra -Werror -static run-gnss-with-qrtr.c -o run-gnss-with-qrtr
cc --sysroot="$headers" -O2 -Wall -Wextra -Werror -shared -fPIC \
 geoclue-gnss-hidl-discovery.c -L"$release/usr/lib64" -L"$release/lib64" \
 -Wl,-z,defs,-z,relro,-z,now -ldl -o geoclue-gnss-hidl-discovery.so
sh -n start-gnss.sh
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
root=$work/payload
private=$root/usr/libexec/marble-official/gnss
install -d "$private" "$root/usr/lib/systemd/user/geoclue-providers-hybris.service.d" "$root/etc/systemd/system/multi-user.target.wants"
install -m755 run-gnss-with-qrtr start-gnss.sh "$private/"
install -m644 geoclue-gnss-hidl-discovery.so "$private/"
install -m644 90-marble-hidl-gnss.conf "$root/usr/lib/systemd/user/geoclue-providers-hybris.service.d/"
install -m644 marble-official-gnss.service "$root/etc/systemd/system/"
ln -s ../marble-official-gnss.service "$root/etc/systemd/system/multi-user.target.wants/marble-official-gnss.service"
find "$root" \( -type f -o -type l \) -printf '/%P\n' | sort > "$work/files"
cat > "$work/gnss.spec" <<'SPEC'
Name: adaptation-marble-halium-gnss
Version: 0.1
Release: 56.10.1
Summary: Marble Qualcomm HIDL GNSS backend for stock GeoClue
License: GPL-2.0-only
BuildArch: aarch64
Requires: adaptation-marble-halium-official-std >= 0.1-17
Requires: geoclue-provider-hybris-binder = 0.3.2-1.11.1.jolla
Requires: systemd, util-linux
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none

%description
Keep the stock vendor GNSS service registered through a private, unprivileged
QRTR launcher, and let the stock GeoClue provider use its full HIDL 2.1 backend.
No location settings or coordinates are installed. State is private and volatile.

%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/

%post
systemctl daemon-reload || :

%postun
if [ "$1" = 0 ]; then systemctl stop marble-official-gnss.service || :; fi
systemctl daemon-reload || :

%files -f %{_sourcedir}/files
SPEC
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/gnss.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-halium-gnss-0.1-56.10.1.aarch64.rpm"
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
rpm -qlp "$rpm"
install -Dm644 "$rpm" "$out/${rpm##*/}"
sha256sum "$out/${rpm##*/}"
