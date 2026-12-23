#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
modules=$(realpath -e -- "${1:?tested start-order module directory}")
out=$(realpath -m -- "${2:?output directory}")
[ "$(modinfo -F version "$modules/snd-soc-aw88261.ko")" = r56.aw88263s3 ]
[ "$(modinfo -F version "$modules/q6apm-dai.ko")" = r56.7.lifecycle2 ]
[ "$(modinfo -F version "$modules/snd-soc-sc8280xp.ko")" = r56.media-start2 ]
for name in snd-soc-aw88261 q6apm-dai snd-soc-sc8280xp; do
 [ "$(modinfo -F vermagic "$modules/$name.ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
done
printf '%s  %s\n' 2c3d7c00bded15d0b34173b1fd62c1d879ae3cf683de21ff65464cc0376f7143 \
 "$modules/q6apm-dai.ko" | sha256sum -c --strict
printf '%s  %s\n' 9dfd6420cb2ec7f96a9604f78e7d8787b15e09ffb83b388767ab4c7861689411 "$modules/snd-soc-aw88261.ko" | sha256sum -c --strict
sh -n "$here/prepare-audio.sh"
python3 "$here/../start-order/validate-prepare-routing.py" "$here/prepare-audio.sh"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
payload=$work/payload
for name in snd-soc-aw88261 q6apm-dai snd-soc-sc8280xp; do
 install -Dm644 "$modules/$name.ko" "$payload/usr/share/marble-native-aw88263s/$name.ko"
done
(cd "$payload/usr/share/marble-native-aw88263s"; sha256sum q6apm-dai.ko snd-soc-aw88261.ko snd-soc-sc8280xp.ko > SHA256SUMS)
install -Dm755 "$here/prepare-audio.sh" "$payload/usr/libexec/marble-native-aw88263s/prepare-audio.sh"
install -Dm644 "$here/../aw88263s/99-aw88263s.conf" "$payload/usr/lib/systemd/system/marble-halium-audio-prepare.service.d/99-aw88263s.conf"
install -Dm644 "$here/../start-order/91-marble-native-aw88263s.conf" "$payload/etc/modprobe.d/91-marble-native-aw88263s.conf"
cat > "$work/audio-start-order.spec" <<'SPEC'
Name: adaptation-marble-native-aw88263s
Version: 0.1
Release: 5
Summary: Attach Marble media startup order after topology registration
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
Attach the media POST policy in the late card probe after topology creates
the actual frontend runtime. Require the exact media CPU/PCM identity and
nonatomic playback before the card is published. Retain candidate-4 AW and
release-3 PCM modules byte for byte; acoustic validation is separate.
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
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-native-aw88263s-0.1-5.aarch64.rpm"
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
rpm -qlp "$rpm"
sha256sum "$rpm"
mkdir -p -- "$out"
install -m644 "$rpm" "$out/"
printf 'audio_start_order_rpm=ready|release=5|modules=3|live_reload=no|boot_image_writes=no\n'
