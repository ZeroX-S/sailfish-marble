#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
baseline=$(realpath -e -- "${1:?standard-19 RPM}")
out=$(realpath -m -- "${2:?output directory}")
printf '%s  %s\n' 40293fe248758b8fedf5c76a280ab097ca4a20905d5c7078f7bc1d687635cc06 "$baseline" | sha256sum -c --strict
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/base"
rpm2cpio "$baseline" | (cd "$work/base";cpio -idm --quiet)
payload=$work/payload
mkdir -p "$payload/usr/libexec/marble-startup"
python3 "$here/patch-session.py" "$work/base/usr/libexec/marble-official/marble-halium-hwc2/start-sidecar-hwc2-session.sh" "$payload/usr/libexec/marble-startup/start-hwc2-session.sh"
install -m755 "$here/prepare-graphics.sh" "$payload/usr/libexec/marble-startup/prepare-graphics.sh"
chmod 755 "$payload/usr/libexec/marble-startup/start-hwc2-session.sh"
install -Dm644 "$here/zz-marble-graphics-start.conf" "$payload/etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf"
install -Dm644 "$here/zz-marble-hwc2-readiness.conf" "$payload/etc/systemd/system/marble-halium-hwc2-session.service.d/zz-marble-hwc2-readiness.conf"
install -Dm644 "$here/zz-marble-camera-after-graphics.conf" "$payload/etc/systemd/system/marble-halium-camera.service.d/zz-marble-camera-after-graphics.conf"
for script in "$payload"/usr/libexec/marble-startup/*.sh;do sh -n "$script";done
cat > "$work/startup.spec" <<'SPEC'
Name: adaptation-marble-startup-readiness
Version: 0.1
Release: 2
Summary: Verify Marble graphics preparation before Android and display startup
License: GPL-2.0-only
BuildArch: aarch64
Requires: adaptation-marble-halium-official-std = 0.1-19
Requires: adaptation-marble-halium-hwc2-session = 0.1-56
Requires: systemd
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Verify the live graphics preparation bind synchronously at Android start.
Wait for a confirmed memfd property in the same Android session before the
unchanged hardware graphics probes and desktop preparation. Start camera
after this graphics gate. Installation reloads metadata without starting,
stopping or restarting live services. No boot image is written.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%post
systemctl daemon-reload || :
%postun
systemctl daemon-reload || :
%files
/usr/libexec/marble-startup
%dir /etc/systemd/system/marble-halium-hwc2-session.service.d
/etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf
/etc/systemd/system/marble-halium-hwc2-session.service.d/zz-marble-hwc2-readiness.conf
/etc/systemd/system/marble-halium-camera.service.d/zz-marble-camera-after-graphics.conf
SPEC
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/startup.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-startup-readiness-0.1-2.aarch64.rpm"
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NEVRA}\n' "$rpm"
sha256sum "$rpm"
mkdir -p "$out";install -m644 "$rpm" "$out/"
