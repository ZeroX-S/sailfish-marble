#!/bin/sh
set -eu

base=${MARBLE_HADK_ROOT:-/var/lib/marble-hadk}
build=${VOICECALL_BUILD:-$base/build-voicecall-audio-v1}
root=${VOICECALL_SYSROOT:-$base/build-camera-viewfinder/root}
pal=${VOICECALL_PAL:-$base/build-peripherals-p1p2/pal/lib}
pal_headers=${VOICECALL_PAL_HEADERS:-$base/sfos-5322/rootfs/tmp/marble-audioreach/repro-pal-matched/source/pal}
devel=$build/devel/usr
pulsedir=$root/usr/lib64/pulseaudio
nemolibs=$root/usr/lib64/pulse-17.0/modules
source=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mode=${1-}

test "$(uname -m)" = aarch64
grep -qx 'VERSION_ID=5.3.0.22' "$root/etc/sailfish-release"

set -- "${CC:-cc}" --sysroot="$root" -B"$root/usr/lib64/" -std=gnu11 -D_GNU_SOURCE \
    -O2 -Wall -Wextra -Werror -fstack-protector-strong \
    -isystem "$devel/include" -isystem "$devel/include/dbus-1.0" \
    -isystem "$devel/lib64/dbus-1.0/include" \
    -Wl,-z,defs,-z,relro,-z,now -L"$root/usr/lib64" \
    -Wl,-rpath-link,"$root/usr/lib64:$root/lib64:$pal:$pulsedir:$nemolibs"
"$@" -fPIC -shared -DPA_MODULE_NAME=module_marble_voicecall -DPACKAGE='"pulseaudio"' \
    -DHAVE_ATOMIC_BUILTINS -DHAVE_ATOMIC_BUILTINS_MEMORY_MODEL -DHAVE_BYTESWAP_H \
    -isystem "$build/nemo/src/common/include" -isystem "$pal_headers" \
    "$source/module-marble-voicecall.c" "$source/pal-voice.c" "$source/marble-jack.c" \
    -Wl,-rpath,/usr/lib64/marble-audioreach:/usr/lib64/pulseaudio:/usr/lib64/pulse-17.0/modules \
    -L"$pulsedir" -L"$nemolibs" -L"$pal" \
    -lpal -lmeego-common -l:libpulsecore-17.0.so -l:libpulsecommon-17.0.so \
    -l:libpulse.so.0 -l:libdbus-1.so.3 -o "$build/module-marble-voicecall.so"

if [ "$mode" = --mock ]; then
    "$@" -fPIC -shared -isystem "$pal_headers" "$source/mock-pal.c" \
        -Wl,-soname,libpal.so -o "$build/mock-libpal.so"
    "$@" -isystem "$devel/include" "$source/verify-voicecall.c" \
        -l:libpulse.so.0 -l:libdbus-1.so.3 -o "$build/verify-voicecall"
fi
