#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
codec=$(realpath -e -- "${1:?tested V9 codec module directory}")
previous=$(realpath -e -- "${2:?accepted candidate5 module directory}")
out=$(realpath -m -- "${3:?output directory}")
[ "$(modinfo -F version "$codec/snd-soc-aw88261.ko")" = r56.aw88263s4-v9 ]
[ "$(modinfo -F vermagic "$codec/snd-soc-aw88261.ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
printf '%s  %s\n' \
 2c3d7c00bded15d0b34173b1fd62c1d879ae3cf683de21ff65464cc0376f7143 "$previous/q6apm-dai.ko" \
 b22945110b420deb54c0c1742eef9b2836ffb7a1574ba42f30cf8405e7abf670 "$previous/snd-soc-sc8280xp.ko" | sha256sum -c --strict
sh -n "$here/prepare-audio.sh"
python3 "$here/../start-order/validate-prepare-routing.py" "$here/prepare-audio.sh"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
payload=$work/payload
for name in q6apm-dai snd-soc-sc8280xp;do
 install -Dm644 "$previous/$name.ko" "$payload/usr/share/marble-native-aw88263s/$name.ko"
done
install -Dm644 "$codec/snd-soc-aw88261.ko" "$payload/usr/share/marble-native-aw88263s/snd-soc-aw88261.ko"
(cd "$payload/usr/share/marble-native-aw88263s";sha256sum q6apm-dai.ko snd-soc-aw88261.ko snd-soc-sc8280xp.ko > SHA256SUMS)
install -Dm755 "$here/prepare-audio.sh" "$payload/usr/libexec/marble-native-aw88263s/prepare-audio.sh"
install -Dm644 "$here/../aw88263s/99-aw88263s.conf" "$payload/usr/lib/systemd/system/marble-halium-audio-prepare.service.d/99-aw88263s.conf"
install -Dm644 "$here/../start-order/91-marble-native-aw88263s.conf" "$payload/etc/modprobe.d/91-marble-native-aw88263s.conf"
cat > "$work/audio.spec" <<'SPEC'
Name: adaptation-marble-native-aw88263s
Version: 0.1
Release: 6
Summary: Align Marble PID2032 reset IRQ and device transactions with V9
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
Match the actual enabled V9 PID2032 probe reset, IRQ work and stage masks,
profile volume fades, PLL fallback, five-attempt startup and device shutdown
transactions. Use a paired DT for reset and IRQ ownership. Retain media-start2
and the Q6 PCM implementation byte for byte. No sound commands or live reload.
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
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/audio.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-native-aw88263s-0.1-6.aarch64.rpm"
rpm -K --nosignature "$rpm"
mkdir -p "$out"
install -m644 "$rpm" "$out/"
sha256sum "$out/$(basename "$rpm")"
