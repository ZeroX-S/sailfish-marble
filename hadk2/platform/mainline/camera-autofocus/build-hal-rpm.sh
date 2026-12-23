#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: LGPL-2.1-or-later
set -euo pipefail
build=$(realpath -e -- "${1:?Android libcamera build directory}")
baseline=$(realpath -e -- "${2:?exported baseline HAL metadata directory}")
out=$(realpath -m -- "${3:?output directory}")
sensor=${4-}
release=${5-1}
gst=${6-}
[[ "$release" =~ ^[1-9][0-9]{0,2}$ ]] || { printf 'invalid camera HAL release\n' >&2; exit 2; }
if [ -n "$sensor" ]; then
 sensor=$(realpath -e -- "$sensor")
 [ "$(modinfo -F vermagic "$sensor")" = '7.2.8 SMP preempt mod_unload aarch64' ]
fi
if [ -n "$gst" ]; then
 gst=$(realpath -e -- "$gst")
 readelf -h "$gst" | grep -Eq 'Machine:[[:space:]]+AArch64'
 readelf -d "$gst" | grep -F 'Shared library: [libgstreamer-1.0.so.0]' >/dev/null
fi
strings "$build/src/android/libcamera-hal.so" | grep -F GraphicBufferMapper >/dev/null
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
payload=$work/payload
hal=$payload/usr/libexec/marble-native-camera-hal
mkdir -p "$hal/runtime/lib64/libcamera/ipa" "$hal/runtime/libexec/libcamera" "$hal/runtime/share"
cp "$build/src/libcamera/base/libcamera-base.so" "$hal/runtime/lib64/"
cp "$build/src/libcamera/libcamera.so" "$hal/runtime/lib64/"
cp "$build/src/android/libcamera-hal.so" "$hal/runtime/lib64/"
cp "$build/src/ipa/softisp/ipa_softisp.so" "$build/src/ipa/softisp/ipa_softisp.so.sign" "$hal/runtime/lib64/libcamera/ipa/"
cp "$build/src/libcamera/proxy/worker/softisp_ipa_proxy" "$hal/runtime/libexec/libcamera/"
cp "$baseline/runtime/share/camera_hal.yaml" "$hal/runtime/share/"
cp "$baseline/SHA256SUMS" "$hal/SHA256SUMS"
if [ -n "$sensor" ]; then
 mkdir -p "$hal/runtime/modules"
 cp "$sensor" "$hal/runtime/modules/ov64b40.ko"
fi
if [ -n "$gst" ]; then
 mkdir -p "$hal/gstreamer-1.0"
 install -m755 "$gst" "$hal/gstreamer-1.0/libgstdroid.so"
 user_drop=$payload/usr/lib/systemd/user/booster-silica-media@jolla-camera.service.d/96-native-camera-focus.conf
 mkdir -p "$(dirname "$user_drop")"
 printf '[Service]\nEnvironment=GST_PLUGIN_PATH_1_0=/usr/libexec/marble-native-camera-hal/gstreamer-1.0\n' > "$user_drop"
fi
python3 - "$hal" <<'PY'
import hashlib,pathlib,sys
p=pathlib.Path(sys.argv[1]);manifest=p/'SHA256SUMS';lines=manifest.read_text().splitlines();changed=0
for i,line in enumerate(lines):
 digest,name=line.split(maxsplit=1)
 assert len(digest)==64 and name.startswith('./')
 if name == './modules/ov64b40.ko' and (p/'runtime/modules/ov64b40.ko').is_file():
  lines[i]=hashlib.sha256((p/'runtime/modules/ov64b40.ko').read_bytes()).hexdigest()+'  '+name;changed+=1
 elif name.startswith('./android-camera3/runtime/'):
  candidate=p/'runtime'/name.removeprefix('./android-camera3/runtime/')
  if candidate.is_file():
   lines[i]=hashlib.sha256(candidate.read_bytes()).hexdigest()+'  '+name;changed+=1
assert changed==7+int((p/'runtime/modules/ov64b40.ko').is_file()),changed
manifest.write_text('\n'.join(lines)+'\n')
PY
drop=$payload/usr/lib/systemd/system/marble-halium-camera.service.d/96-native-camera-hal.conf
mkdir -p "$(dirname "$drop")"
printf '[Service]\nBindReadOnlyPaths=\n' > "$drop"
for file in lib64/libcamera-base.so lib64/libcamera.so lib64/libcamera-hal.so lib64/libcamera/ipa/ipa_softisp.so lib64/libcamera/ipa/ipa_softisp.so.sign libexec/libcamera/softisp_ipa_proxy share/camera_hal.yaml; do
 printf 'BindReadOnlyPaths=/usr/libexec/marble-native-camera-hal/runtime/%s:/usr/share/marble-halium/camera/android-camera3/runtime/%s\n' "$file" "$file" >> "$drop"
done
printf 'BindReadOnlyPaths=/usr/libexec/marble-native-camera-hal/SHA256SUMS:/usr/share/marble-halium/camera/SHA256SUMS\n' >> "$drop"
if [ -n "$sensor" ]; then
 printf 'BindReadOnlyPaths=/usr/libexec/marble-native-camera-hal/runtime/modules/ov64b40.ko:/usr/share/marble-halium/camera/modules/ov64b40.ko\n' >> "$drop"
fi
cat > "$work/hal.spec" <<'SPEC'
Name: adaptation-marble-native-camera-hal
Version: 0.1
Release: @RELEASE@
Summary: Native Marble Camera3 contrast autofocus support
License: LGPL-2.1-or-later
BuildArch: aarch64
AutoReqProv: no
Requires: adaptation-marble-native-camera-focus >= 0.1-1
Requires: adaptation-marble-halium-camera >= 0.1-56.5
Requires: adaptation-marble-halium-official-std >= 0.1-19
Requires: systemd
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Private coherent Android Camera3 runtime with native lens controls, contrast
autofocus, touch regions and measured AF result states. The standard camera
payload and the accepted previous HAL remain available for package rollback.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%post
systemctl daemon-reload || :
%postun
systemctl daemon-reload || :
%files
/usr/libexec/marble-native-camera-hal
/usr/lib/systemd/system/marble-halium-camera.service.d/96-native-camera-hal.conf
SPEC
if [ -n "$gst" ]; then
 printf '/usr/lib/systemd/user/booster-silica-media@jolla-camera.service.d/96-native-camera-focus.conf\n' >> "$work/hal.spec"
fi
sed -i "s/@RELEASE@/$release/" "$work/hal.spec"
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/hal.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-native-camera-hal-0.1-$release.aarch64.rpm"
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
sha256sum "$rpm"
mkdir -p -- "$out"
install -m644 "$rpm" "$out/"
