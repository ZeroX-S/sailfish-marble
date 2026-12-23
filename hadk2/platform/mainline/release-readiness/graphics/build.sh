#!/bin/bash
set -euo pipefail
export LC_ALL=C
s=/var/lib/marble-hadk/build-qtwayland-premul/build.de5HJn/sysroot
cc=$s/usr/bin/gcc
[ "$("$cc" -dumpmachine)" = aarch64-meego-linux-gnu ]
"$cc" --version|head -1
"$cc" -std=gnu11 --sysroot="$s" -B"$s/usr/lib64/" -B/usr/bin/ -O2 -Wall -Wextra -Werror -D_FORTIFY_SOURCE=2 -fPIE -fstack-protector-strong -pie frames.c -L"$s/usr/lib64" -L"$s/lib64" -Wl,-rpath-link,"$s/usr/lib64" -Wl,-rpath-link,"$s/lib64" -Wl,-z,now,-z,relro -lEGL -o frames
readelf -d frames|grep NEEDED
readelf -h frames|grep AArch64
sha256sum frames frames.c
