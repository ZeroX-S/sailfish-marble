#!/bin/bash
set -euo pipefail
s=/var/lib/marble-hadk/build-qtwayland-premul/build.de5HJn/sysroot
export LC_ALL=C SOURCE_DATE_EPOCH=1797552000 PKG_CONFIG_LIBDIR=$s/usr/lib64/pkgconfig PKG_CONFIG_SYSROOT_DIR=$s
[ "$(pkg-config --modversion Qt5Quick)" = 5.6.3 ]
common=(--sysroot="$s" -B"$s/usr/lib64/" -B/usr/bin/ -O2 -Wall -Wextra -Werror -D_FORTIFY_SOURCE=2 -fstack-protector-strong -pie -L"$s/usr/lib64" -L"$s/lib64" -Wl,-rpath-link,"$s/usr/lib64" -Wl,-rpath-link,"$s/lib64" -Wl,-z,now,-z,relro)
"$s/usr/bin/gcc" -std=gnu11 -DQT_CLIENT -fPIE "${common[@]}" wayland-test.c -lwayland-server -o qt-server
read -r -a qt <<< "$(pkg-config --cflags --libs Qt5Quick)"
"$s/usr/bin/g++" -std=c++14 -Wno-deprecated-declarations -Wno-deprecated-copy -Wno-class-memaccess -fPIC "${common[@]}" qt-window.cpp "${qt[@]}" -lGLESv2 -o qt-window
readelf -d qt-window|grep NEEDED
sha256sum qt-window qt-server wayland-test.c qt-server.inc qt-window.cpp
