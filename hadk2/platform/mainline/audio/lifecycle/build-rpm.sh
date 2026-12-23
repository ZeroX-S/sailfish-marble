#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
modules=$(realpath -e -- "${1:?tested lifecycle module directory}")
out=$(realpath -m -- "${2:?output directory}")
[ "$(modinfo -F version "$modules/snd-soc-aw88261.ko")" = r56.aw88263s2 ]
[ "$(modinfo -F version "$modules/q6apm-dai.ko")" = r56.7.lifecycle2 ]
for name in snd-soc-aw88261 q6apm-dai; do
 [ "$(modinfo -F vermagic "$modules/$name.ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
done
sh -n "$here/prepare-audio.sh"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
payload=$work/payload
for name in snd-soc-aw88261 q6apm-dai; do
 install -Dm644 "$modules/$name.ko" "$payload/usr/share/marble-native-aw88263s/$name.ko"
done
(cd "$payload/usr/share/marble-native-aw88263s"; sha256sum q6apm-dai.ko snd-soc-aw88261.ko > SHA256SUMS)
install -Dm755 "$here/prepare-audio.sh" "$payload/usr/libexec/marble-native-aw88263s/prepare-audio.sh"
install -Dm644 "$here/../aw88263s/99-aw88263s.conf" "$payload/usr/lib/systemd/system/marble-halium-audio-prepare.service.d/99-aw88263s.conf"
install -Dm644 "$here/91-marble-native-aw88263s.conf" "$payload/etc/modprobe.d/91-marble-native-aw88263s.conf"
cat > "$work/audio-lifecycle.spec" <<'SPEC'
Name: adaptation-marble-native-aw88263s
Version: 0.1
Release: 3
Summary: Native Marble audio initialisation, shutdown and suspend recovery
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
Correct the AW88263S register layout and lifecycle. Prepare the amplifier
while muted, require the PCM start transition and stable analog/clock state,
cancel stale work before suspend, and invalidate power-loss state on resume.
Resynchronise normal PCM queues on prepare and suspend; never queue stopped
or stale buffers to AudioReach. The native voice PCM protocol is preserved.
Report exact completed-period positions, wrap a full ring to zero, and ignore
the core's stale completion counter until a valid completion in the new run.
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
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/audio-lifecycle.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-native-aw88263s-0.1-3.aarch64.rpm"
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
rpm -qlp "$rpm"
sha256sum "$rpm"
mkdir -p -- "$out"
install -m644 "$rpm" "$out/"
printf 'audio_lifecycle_rpm=ready|release=3|modules=2|live_reload=no|boot_image_writes=no\n'
