#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
modules=$(realpath -e -- "${1:?tested start-order module directory}")
out=$(realpath -m -- "${2:?output directory}")
[ "$(modinfo -F version "$modules/snd-soc-aw88261.ko")" = r56.aw88263s3 ]
[ "$(modinfo -F version "$modules/q6apm-dai.ko")" = r56.7.lifecycle2 ]
[ "$(modinfo -F version "$modules/snd-soc-sc8280xp.ko")" = r56.media-start1 ]
for name in snd-soc-aw88261 q6apm-dai snd-soc-sc8280xp; do
 [ "$(modinfo -F vermagic "$modules/$name.ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
done
printf '%s  %s\n' 2c3d7c00bded15d0b34173b1fd62c1d879ae3cf683de21ff65464cc0376f7143 \
 "$modules/q6apm-dai.ko" | sha256sum -c --strict
sh -n "$here/prepare-audio.sh"
python3 "$here/validate-prepare-routing.py" "$here/prepare-audio.sh"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
payload=$work/payload
for name in snd-soc-aw88261 q6apm-dai snd-soc-sc8280xp; do
 install -Dm644 "$modules/$name.ko" "$payload/usr/share/marble-native-aw88263s/$name.ko"
done
(cd "$payload/usr/share/marble-native-aw88263s"; sha256sum q6apm-dai.ko snd-soc-aw88261.ko snd-soc-sc8280xp.ko > SHA256SUMS)
install -Dm755 "$here/prepare-audio.sh" "$payload/usr/libexec/marble-native-aw88263s/prepare-audio.sh"
install -Dm644 "$here/../aw88263s/99-aw88263s.conf" "$payload/usr/lib/systemd/system/marble-halium-audio-prepare.service.d/99-aw88263s.conf"
install -Dm644 "$here/91-marble-native-aw88263s.conf" "$payload/etc/modprobe.d/91-marble-native-aw88263s.conf"
cat > "$work/audio-start-order.spec" <<'SPEC'
Name: adaptation-marble-native-aw88263s
Version: 0.1
Release: 4
Summary: Ordered native Marble media and synchronous amplifier startup
License: GPL-2.0-only
BuildArch: aarch64
Requires: adaptation-marble-halium-audio = 0.1-56.6
Requires: adaptation-marble-halium-voicecall = 0.1-56.7
Requires: adaptation-marble-halium-official-std = 0.1-19
Requires: systemd
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Start Marble's ordinary media backend and both amplifiers before its frontend
submits PCM. Poll real PLL and analog readiness in the existing nonatomic
callback; propagate startup failures before sending audio data. Preserve the
native voice path and the release-3 PCM queue/pointer module byte for byte.
Retain the register, shutdown and suspend fixes from the previous private
package. Acoustic validation is separate from offline driver tests.
Activation requires an ordinary boot. Installation reloads systemd metadata
and never unloads the live sound card or writes a boot image.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%post
systemctl daemon-reload || :
%postun
systemctl daemon-reload || :
%files
/etc/modprobe.d/91-marble-native-aw88263s.conf
/usr/share/marble-native-aw88263s
/usr/libexec/marble-native-aw88263s
/usr/lib/systemd/system/marble-halium-audio-prepare.service.d/99-aw88263s.conf
SPEC
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/audio-start-order.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-native-aw88263s-0.1-4.aarch64.rpm"
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
rpm -qlp "$rpm"
sha256sum "$rpm"
mkdir -p -- "$out"
install -m644 "$rpm" "$out/"
printf 'audio_start_order_rpm=ready|release=4|modules=3|live_reload=no|boot_image_writes=no\n'
