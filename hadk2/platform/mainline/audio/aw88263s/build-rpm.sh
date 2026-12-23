#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
module=$(realpath -e -- "${1:?tested snd-soc-aw88261.ko}")
out=$(realpath -m -- "${2:?output directory}")
[ "$(modinfo -F version "$module")" = r56.aw88263s1 ]
[ "$(modinfo -F vermagic "$module")" = '7.2.8 SMP preempt mod_unload aarch64' ]
sh -n "$here/prepare-audio.sh"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
payload=$work/payload
install -Dm644 "$module" "$payload/usr/share/marble-native-aw88263s/snd-soc-aw88261.ko"
(cd "$payload/usr/share/marble-native-aw88263s"; sha256sum snd-soc-aw88261.ko > SHA256SUMS)
install -Dm755 "$here/prepare-audio.sh" "$payload/usr/libexec/marble-native-aw88263s/prepare-audio.sh"
install -Dm644 "$here/99-aw88263s.conf" "$payload/usr/lib/systemd/system/marble-halium-audio-prepare.service.d/99-aw88263s.conf"
install -Dm644 "$here/91-marble-native-aw88263s.conf" "$payload/etc/modprobe.d/91-marble-native-aw88263s.conf"
cat > "$work/aw88263s.spec" <<'SPEC'
Name: adaptation-marble-native-aw88263s
Version: 0.1
Release: 1
Summary: Correct 0x2032 amplifier register access for native Marble audio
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
Use AW88263S-specific volume, hardware mute, I2S feedback and calibration
registers on the 0x2032 amplifiers. Retain the stock ACF Music/Receiver
profiles, UCM settings, PCM format and PulseAudio policy. The startup
transaction loads the verified module at the next ordinary boot. It does
not unload the live sound card or replace the installed kernel/boot image.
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
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/aw88263s.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-native-aw88263s-0.1-1.aarch64.rpm"
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
rpm -qlp "$rpm"
sha256sum "$rpm"
mkdir -p -- "$out"
install -m644 "$rpm" "$out/"
printf 'aw88263s_rpm_build=ready|release=1|module=r56.aw88263s1|live_reload=no\n'
