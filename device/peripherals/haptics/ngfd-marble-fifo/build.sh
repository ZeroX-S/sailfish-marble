#!/usr/bin/env bash
# Run in the ARM64 Lima builder with a Sailfish OS 5.3.0.22 development root.
set -euo pipefail
base=/var/lib/marble-hadk
build=$base/build-p10-haptics-fix
sysroot=${1:-$base/build-camera-viewfinder/root}
ngfd=$base/marble-ngfd-1.4.13
src=$(cd "$(dirname "$0")" && pwd)
out=$build/out
[[ $(uname -m) == aarch64 ]]
grep -q '^VERSION_ID=5.3.0.22$' "$sysroot/etc/sailfish-release"
[[ -f $sysroot/usr/lib64/Scrt1.o && -f $sysroot/usr/include/glib-2.0/glib.h ]]
mkdir -p "$out"
flags=(--sysroot="$sysroot" -O2 -Wall -Wextra -Werror -fstack-protector-strong
    -isystem "$sysroot/usr/include"
    -isystem "$sysroot/usr/include/glib-2.0"
    -isystem "$sysroot/usr/lib64/glib-2.0/include"
    -L"$sysroot/usr/lib64" -L"$sysroot/lib64"
    -Wl,-rpath-link,"$sysroot/usr/lib64" -Wl,-rpath-link,"$sysroot/lib64")
crt=(-B"$sysroot/usr/lib64/" -Wl,--dynamic-linker,/lib/ld-linux-aarch64.so.1)
gcc "${flags[@]}" -I"$ngfd/src/include" -fPIC -shared \
    "$src/plugin.c" "$src/hap520.c" -o "$out/libngfd_ffmemless.so" -lglib-2.0 -lm
gcc "${flags[@]}" "${crt[@]}" \
    "$src/marble-haptics-verify.c" "$src/hap520.c" -o "$out/marble-haptics-verify" \
    -lgio-2.0 -lgobject-2.0 -lglib-2.0 -lm
install -m 644 "$ngfd/COPYING" "$out/ngfd.LICENSE"
readelf -h -d -V "$out/libngfd_ffmemless.so" "$out/marble-haptics-verify"
gcc "${flags[@]}" "${crt[@]}" "$src/verify/uinput-capture.c" -o "$out/uinput-capture"
