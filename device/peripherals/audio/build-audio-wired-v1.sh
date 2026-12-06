#!/bin/bash
# Build inside ARM64 Lima. The root tree is the Stage 3 Sailfish 5.3.0.22 image.
set -euo pipefail
build=/var/lib/marble-hadk/build-p10-audio-wired
src=$(cd -- "$(dirname -- "$0")" && pwd -P)
root=$build/root
pal=$root/usr/lib64/marble-audioreach
pal_headers=/var/lib/marble-hadk/sfos-5322/rootfs/tmp/marble-audioreach/repro-pal-matched/source/pal
test "$(uname -m)" = aarch64
grep -qx 'VERSION_ID=5.3.0.22' "$root/etc/sailfish-release"
export VOICECALL_BUILD=$build VOICECALL_SYSROOT=$root VOICECALL_PAL=$pal
"$src/voicecall/build.sh" --mock
cc --sysroot="$root" -B"$root/usr/lib64/" -std=gnu11 -O2 -Wall -Wextra -Werror \
    -fPIC -DPIC -shared -fstack-protector-strong -isystem "$build/devel/usr/include" \
    -isystem "$pal_headers" "$src/pcm-marble-pal.c" -L"$pal" -L"$root/usr/lib64" \
    -lpal -l:libasound.so.2 -pthread -Wl,-z,defs,-z,relro,-z,now \
    -Wl,--disable-new-dtags,-rpath,/usr/lib64/marble-audioreach \
    -Wl,-rpath-link,"$root/usr/lib64:$pal" -o "$build/libasound_module_pcm_marble_pal.so"
release=$build/release
install -D -m 0755 "$src/install-audio-wired-v1.sh" "$release/install-audio-wired-v1.sh"
payload=$release/payload
install -D -m 0644 "$build/module-marble-voicecall.so" "$payload/usr/lib64/pulse-17.0/modules/module-marble-voicecall.so"
install -D -m 0644 "$build/libasound_module_pcm_marble_pal.so" "$payload/usr/lib64/alsa-lib/libasound_module_pcm_marble_pal.so"
install -D -m 0644 "$src/marble.pa" "$payload/etc/pulse/marble.pa"
install -D -m 0644 "$src/x-maemo-match.table" "$payload/etc/pulse/x-maemo-match.table"
install -D -m 0644 "$src/voicecall/marble-voicecall.pa" "$payload/etc/pulse/marble-voicecall.pa"
install -D -m 0644 "$src/voicecall/96-marble-voicecall.conf" "$payload/usr/lib/systemd/user/pulseaudio.service.d/96-marble-voicecall.conf"
install -D -m 0644 "$src/voicecall/96-marble-voicecall-dbus.conf" "$payload/etc/dbus-1/system.d/96-marble-voicecall-dbus.conf"
install -D -m 0644 "$src/96-marble-jack.rules" "$payload/etc/udev/rules.d/96-marble-jack.rules"
install -D -m 0644 "$src/conf.d/95-marble.conf" "$payload/etc/alsa/conf.d/95-marble.conf"
install -D -m 0644 "$src/ucm2/HiFi.conf" "$payload/usr/share/alsa/ucm2/Marble/HiFi.conf"
install -D -m 0644 "$src/ucm2/Marble.conf" "$payload/usr/share/alsa/ucm2/Marble/Marble.conf"
install -D -m 0644 "$src/ucm2/ukee-mtp-snd-card.conf" \
    "$payload/usr/share/alsa/ucm2/conf.d/ukee-mtp-snd-ca/ukee-mtp-snd-card.conf"
(cd "$payload" && find . -type f -printf '%P\n' | LC_ALL=C sort) > "$release/FILES"
cd "$release"
{
    sha256sum FILES install-audio-wired-v1.sh
    while IFS= read -r path; do sha256sum "payload/$path"; done < FILES
} > SHA256SUMS
sha256sum -c SHA256SUMS
file "$build/"*.so
