#!/bin/bash
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
root=/var/lib/marble-hadk/halium-api32/release-5.3.0.26/official-userland/resolver-root
devel=/var/lib/marble-hadk/build-p10-audio-wired/devel/usr
pulse=$root/usr/lib64/pulseaudio
grep -Fxq VERSION_ID=5.3.0.26 "$root/etc/sailfish-release"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ln -s "$root/lib64/libc.so.6" "$tmp/libc.so"
cc -O2 -std=gnu11 -D_GNU_SOURCE -Wall -Wextra -Werror -fstack-protector-strong \
    -fPIC -shared -DPA_MODULE_NAME=module_marble_media_role -DPACKAGE=\"pulseaudio\" \
    -DHAVE_ATOMIC_BUILTINS -DHAVE_ATOMIC_BUILTINS_MEMORY_MODEL -DHAVE_BYTESWAP_H \
    -isystem "$devel/include" -L"$tmp" -L"$root/usr/lib64" -L"$root/lib64" \
    -Wl,-z,defs,-z,relro,-z,now -Wl,-rpath-link,"$root/lib64:$root/usr/lib64:$pulse" \
    "$here/module-marble-media-role.c" -Wl,-rpath,/usr/lib64/pulseaudio -L"$pulse" \
    -l:libpulsecore-17.0.so -l:libpulsecommon-17.0.so -l:libpulse.so.0 \
    "$root/lib/ld-linux-aarch64.so.1" -o "$1"
readelf -d "$1" |grep -E 'NEEDED|RUNPATH'
