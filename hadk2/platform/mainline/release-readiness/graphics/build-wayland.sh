#!/bin/bash
set -euo pipefail
s=/var/lib/marble-hadk/build-qtwayland-premul/build.de5HJn/sysroot
cc=$s/usr/bin/gcc
[ "$("$cc" -dumpmachine)" = aarch64-meego-linux-gnu ]
export LC_ALL=C SOURCE_DATE_EPOCH=1797552000
# Retain the standalone translation unit's line numbers, which are embedded
# by CHECK(). The additional Qt server sections share the implementation.
src=$(mktemp -d)
trap 'rm -rf -- "$src"' EXIT
awk '/^#ifdef QT_CLIENT$/{drop=1; next} /^#(else|endif)$/{drop=0; next} !drop' wayland-test.c > "$src/wayland-test.c"
echo "d6c464d5e44e825f8dba725113dd41501f3d6c88c63dea1aef7fff91d3deb787  $src/wayland-test.c"|sha256sum --quiet -c -
"$cc" -std=gnu11 --sysroot="$s" -B"$s/usr/lib64/" -B/usr/bin/ -O2 -Wall -Wextra -Werror -D_FORTIFY_SOURCE=2 -fPIE -fstack-protector-strong -pie "$src/wayland-test.c" -L"$s/usr/lib64" -L"$s/lib64" -Wl,-rpath-link,"$s/usr/lib64" -Wl,-rpath-link,"$s/lib64" -Wl,-z,now,-z,relro -lEGL -lGLESv2 -lwayland-client -lwayland-server -lwayland-egl -o wayland-test
readelf -d wayland-test|grep NEEDED
sha256sum wayland-test
(cd "$src";sha256sum wayland-test.c)
