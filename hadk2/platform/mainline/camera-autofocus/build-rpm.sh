#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
kernel=$(realpath -e -- "${1:?prepared native 7.2.8 kernel tree}")
out=$(realpath -m -- "${2:?output directory}")
[ "$(make -s -C "$kernel" LLVM=-19 kernelrelease)" = 7.2.8 ]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/module"
cp "$here/Makefile" "$here/marble-focus-overlay.c" "$work/module/"
cp "$kernel/drivers/media/i2c/dw9768.c" "$work/module/"
dtc -@ -I dts -O dtb -o "$work/module/marble-focus.dtbo" "$here/marble-focus.dts"
# The live base DT deliberately has no __symbols__. Local fixups are needed
# for the newly allocated lens phandle; exporting symbols is unnecessary.
fdtput -r "$work/module/marble-focus.dtbo" /__symbols__
python3 - "$work/module" <<'PY'
import pathlib,sys
p=pathlib.Path(sys.argv[1]);b=(p/'marble-focus.dtbo').read_bytes()
(p/'marble-focus-blob.h').write_text('static const unsigned char marble_focus_blob[] __aligned(8) = {\n'+','.join(f'0x{x:02x}' for x in b)+'\n};\n')
PY
make -C "$kernel" M="$work/module" LLVM=-19 modules
mkdir -p "$work/payload/usr/share/marble-native-camera-focus"
cp "$work/module/dw9768.ko" "$work/module/marble-focus-overlay.ko" "$work/payload/usr/share/marble-native-camera-focus/"
(cd "$work/payload/usr/share/marble-native-camera-focus"; sha256sum ./*.ko > SHA256SUMS)
install -Dm755 "$here/prepare.sh" "$work/payload/usr/libexec/marble-native-camera-focus/prepare"
install -Dm644 "$here/marble-native-camera-focus.service" "$work/payload/usr/lib/systemd/system/marble-native-camera-focus.service"
install -Dm644 "$here/90-native-focus.conf" "$work/payload/usr/lib/systemd/system/marble-halium-camera.service.d/90-native-focus.conf"
cat > "$work/focus.spec" <<'SPEC'
Name: adaptation-marble-native-camera-focus
Version: 0.1
Release: 2
Summary: Native GT9764 lens attachment for the Marble main camera
License: GPL-2.0-only
BuildArch: aarch64
Requires: adaptation-marble-halium-camera >= 0.1-56.5
Requires: adaptation-marble-halium-official-std >= 0.1-19
Requires: systemd
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Board-checked, removable native lens driver and device-tree attachment.
The oneshot runs before sensor discovery and does not rebind live sensors.
The actuator uses an eight-second bounded runtime autosuspend window.
No boot image, permanent DT, Android partition, or camera UI is replaced.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%post
systemctl daemon-reload || :
%postun
systemctl daemon-reload || :
%files
/usr/share/marble-native-camera-focus
/usr/libexec/marble-native-camera-focus
/usr/lib/systemd/system/marble-native-camera-focus.service
/usr/lib/systemd/system/marble-halium-camera.service.d/90-native-focus.conf
SPEC
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/focus.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-native-camera-focus-0.1-2.aarch64.rpm"
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
sha256sum "$rpm"
mkdir -p -- "$out"
install -m644 "$rpm" "$out/"
