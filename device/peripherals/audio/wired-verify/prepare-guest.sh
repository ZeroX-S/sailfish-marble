#!/bin/bash
set -euo pipefail
base=/var/lib/marble-hadk
build=$base/build-p10-audio-wired
root=$build/root
src=$(cd -- "$(dirname -- "$0")" && pwd -P)
cc --sysroot="$root" -B"$root/usr/lib64/" -D_GNU_SOURCE -O2 -Wall -Wextra -Werror \
    "$src/jack-fixture.c" -o "$build/jack-fixture"

install -d "$root/test/release" "$root/test/mock"
cp -a "$build/release/." "$root/test/release/"
cp "$src/guest.sh" "$build/card-fixture.ko" "$build/jack-fixture" "$build/verify-voicecall" "$root/test/"
install -m 0644 "$build/mock-libpal.so" "$root/test/mock/libpal.so"
rpm2cpio "$build"/rpms/pulseaudio-modules-nemo-parameters-*.rpm | (cd "$root" && cpio -idmu --quiet)
rpm2cpio "$build"/rpms/pulseaudio-policy-enforcement-*.rpm | (cd "$root" && cpio -idmu --quiet)
test -x "$root/usr/sbin/runuser"
truncate -s 2300M "$build/guest.ext4"
mkfs.ext4 -q -F -d "$root" "$build/guest.ext4"
