#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
base=$(realpath -e -- "${1:?base battery56 RPM}")
out=$(realpath -m -- "${2:?output directory}")
printf '%s  %s\n' 5308dc56a60bb6ec3ec13c05eeac01364b7ea1964ac0d1f3cfcfea33aa4be81c "$base" | sha256sum -c --strict
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/payload"
rpm2cpio "$base" | (cd "$work/payload"; cpio -idm --quiet)
module_before=$(sha256sum "$work/payload/usr/share/marble-halium/battery/qcom_battmgr.ko" | cut -d ' ' -f1)
unlink "$work/payload/usr/lib/systemd/system/marble-halium-development.target.wants/marble-halium-battery.service"
rmdir "$work/payload/usr/lib/systemd/system/marble-halium-development.target.wants"
install -m755 "$here/prepare-native-battery.sh" "$work/payload/usr/libexec/marble-halium-battery/prepare.sh"
install -m644 "$here/marble-halium-battery.service" "$work/payload/usr/lib/systemd/system/marble-halium-battery.service"
install -Dm644 "$here/95-marble-native.conf" "$work/payload/usr/lib/systemd/system/marble-halium-battery.service.d/95-marble-native.conf"
install -Dm644 "$here/90-marble-hw-settings.ini" "$work/payload/usr/share/csd/settings.d/90-marble-hw-settings.ini"
(cd "$work/payload/usr/share/marble-halium/battery"; sha256sum qcom_battmgr.ko > kernel-module.sha256; cp kernel-module.sha256 SHA256SUMS)
[ "$(sha256sum "$work/payload/usr/share/marble-halium/battery/qcom_battmgr.ko" | cut -d ' ' -f1)" = "$module_before" ]
cat > "$work/battery.spec" <<'SPEC'
Name: adaptation-marble-halium-battery
Version: 0.1
Release: 56.2
Summary: Native Marble battery readiness and Sailfish battery UI features
License: GPL-2.0-only
BuildArch: aarch64
Requires: adaptation-marble-halium-official-std >= 0.1-19
Requires: adaptation-marble-halium-physical-radio >= 0.1-56
Requires: systemd
Requires: ssu-sysinfo
Requires: /sbin/modprobe
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none

%description
Use native qcom-battmgr readiness and declare the verified Battery and
USBCharging hardware features to Sailfish's standard status indicator.
The matched kernel module bytes are unchanged. No synthetic battery value
or background polling daemon is installed.

%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/

%post
systemctl daemon-reload || :

%postun
systemctl daemon-reload || :

%files
/usr/lib/systemd/system/marble-halium-battery.service
/usr/lib/systemd/system/marble-halium-battery.service.d/95-marble-native.conf
/usr/libexec/marble-halium-battery/prepare.sh
/usr/share/csd/settings.d/90-marble-hw-settings.ini
/usr/share/marble-halium/battery/qcom_battmgr.ko
/usr/share/marble-halium/battery/SHA256SUMS
/usr/share/marble-halium/battery/kernel-module.sha256
SPEC
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/battery.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-halium-battery-0.1-56.2.aarch64.rpm"
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
sha256sum "$rpm"
mkdir -p -- "$out"
install -m644 "$rpm" "$out/"
