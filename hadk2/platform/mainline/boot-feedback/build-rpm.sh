#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
out=$(realpath -m -- "${1:?output directory}")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cc -std=c11 -O2 -Wall -Wextra -Werror -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
 -Wl,-z,relro,-z,now "$here/boot-feedback.c" -ldl -lm -o "$work/boot-feedback"
cc -std=c11 -O2 -Wall -Wextra -Werror "$here/test-state.c" -o "$work/test-state"
"$work/test-state"
cc -std=c11 -O2 -Wall -Wextra -Werror "$here/test-native.c" -ldl -lm -o "$work/test-native"
"$work/test-native"
cc -std=c11 -O2 -Wall -Wextra -Werror "$here/test-readiness.c" -ldl -lm -o "$work/test-readiness"
"$work/test-readiness"
mkdir -p "$out/previews"
for stage in progress slow failure timeout;do "$work/boot-feedback" --preview "$out/previews/$stage.ppm" "$stage";done
payload=$work/payload
install -Dm755 "$work/boot-feedback" "$payload/usr/libexec/marble-boot-feedback/boot-feedback"
install -Dm644 "$here/marble-boot-feedback.service" "$payload/usr/lib/systemd/system/marble-boot-feedback.service"
install -Dm644 "$here/FONT-LICENSE.txt" "$payload/usr/share/doc/adaptation-marble-boot-feedback/FONT-LICENSE.txt"
cat > "$work/feedback.spec" <<'SPEC'
Name: adaptation-marble-boot-feedback
Version: 0.1
Release: 3
Summary: Display actual boot stages and bounded startup failure feedback
License: GPL-2.0-only AND OFL-1.1
BuildArch: aarch64
Requires: adaptation-marble-halium-official-std = 0.1-19
Requires: adaptation-marble-startup-readiness = 0.1-2
Requires: systemd
Requires: libsystemd.so.0()(64bit)
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Draw early startup progress into the existing fbdev scanout, observe real
critical systemd unit states, and hand display ownership to the real Sailfish
desktop. Show a named failed service or a bounded timeout. Never restart boot
services, change slot state, or initiate a reboot. No launcher entries.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%post
systemctl daemon-reload || :
systemctl enable marble-boot-feedback.service || :
%preun
if [ "$1" -eq 0 ]; then systemctl disable marble-boot-feedback.service || :; fi
%postun
systemctl daemon-reload || :
%files
/usr/libexec/marble-boot-feedback
/usr/lib/systemd/system/marble-boot-feedback.service
/usr/share/doc/adaptation-marble-boot-feedback
SPEC
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$work/feedback.spec"
rpm="$work/rpmbuild/RPMS/aarch64/adaptation-marble-boot-feedback-0.1-3.aarch64.rpm"
rpm -K --nosignature "$rpm"
mkdir -p "$out";install -m644 "$rpm" "$out/"
install -m755 "$work/boot-feedback" "$out/boot-feedback"
sha256sum "$out/boot-feedback" "$out/$(basename "$rpm")"
