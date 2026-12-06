#!/bin/sh
set -eu
source=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
build=${VOICECALL_BUILD:-/var/lib/marble-hadk/build-voicecall-audio-v1}
release=${1:?Usage: stage.sh RELEASE_DIRECTORY}
mkdir -p "$release/payload/etc/dbus-1/system.d" "$release/payload/etc/pulse" \
    "$release/payload/etc/systemd/user/pulseaudio.service.d" "$release/payload/usr/lib64/pulse-17.0/modules"
cp "$source/install-voicecall-audio-v1.sh" "$release/"
cp "$source/96-marble-voicecall-dbus.conf" "$release/payload/etc/dbus-1/system.d/"
cp "$source/marble-voicecall.pa" "$release/payload/etc/pulse/"
# The standalone P3 package targets the older P1 marble.pa, which has no
# voice-module load before udev discovery.
printf '%s\n' .nofail 'load-module module-marble-voicecall' .fail >> "$release/payload/etc/pulse/marble-voicecall.pa"
cp "$source/96-marble-voicecall.conf" "$release/payload/etc/systemd/user/pulseaudio.service.d/"
cp "$build/module-marble-voicecall.so" "$release/payload/usr/lib64/pulse-17.0/modules/"
cd "$release"
find payload -type f | LC_ALL=C sort > .payload-files
{ printf '%s\n' install-voicecall-audio-v1.sh; cat .payload-files; } | while IFS= read -r path; do
    sha256sum "$path"
done > SHA256SUMS
rm .payload-files
sha256sum -c SHA256SUMS
