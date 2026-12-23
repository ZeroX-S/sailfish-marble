#!/bin/bash
set -euo pipefail
base=/var/lib/marble-hadk
headers=${MARBLE_HEADERS:-$base/build-p10-camera-capture/root}
release=${MARBLE_RELEASE:-$base/halium-api32/release-5.3.0.26/official-userland/resolver-root}
moc=${MARBLE_MOC:-$base/sfos-5322/rootfs/usr/lib64/qt5/bin/moc}
qt=$headers/usr/include/qt5
lib=$release/usr/lib64
grep -Fx 'VERSION_ID=5.3.0.26' "$release/etc/sailfish-release"
"$moc" -I"$qt/QtMultimedia/5.6.2/QtMultimedia" marblevideobackend.h -o moc_marblevideobackend.cpp
common=(--sysroot="$headers" -O2 -Wall -Wextra -Werror -std=c++11 -fPIC -fvisibility=hidden \
    -DQT_NO_KEYWORDS -DQT_NO_DEBUG \
    -isystem "$qt" -isystem "$qt/QtCore" -isystem "$qt/QtGui" \
    -isystem "$qt/QtQml" -isystem "$qt/QtQuick" -isystem "$qt/QtMultimedia" \
    -isystem "$qt/QtCore/5.6.3/QtCore" -isystem "$qt/QtGui/5.6.3/QtGui" \
    -isystem "$qt/QtMultimedia/5.6.2/QtMultimedia" \
    -isystem "$headers/usr/include/gstreamer-1.0" -isystem "$headers/usr/include/glib-2.0" \
    -isystem "$headers/usr/lib64/glib-2.0/include" -L"$lib" -L"$release/lib64" \
    -Wl,-z,defs,-z,relro,-z,now -Wl,-rpath-link,"$lib:$release/lib64" \
    )
libs=(
    -l:libQt5MultimediaQuick_p.so.5 -l:libQt5Quick.so.5 -l:libQt5Multimedia.so.5 \
    -l:libqgsttools_p.so.1 -l:libQt5Gui.so.5 -l:libQt5Core.so.5 -l:libGLESv2.so.2 \
    -l:libgstvideo-1.0.so.0 -l:libgstbase-1.0.so.0 -l:libgstreamer-1.0.so.0 \
    -l:libgobject-2.0.so.0 -l:libglib-2.0.so.0)
c++ "${common[@]}" -shared marblevideobackend.cpp moc_marblevideobackend.cpp     "${libs[@]}" -o libgstmarblevideobackend.so
if [[ ${1:-} == --check ]]; then
    c++ "${common[@]}" check-nv21.cpp moc_marblevideobackend.cpp "${libs[@]}" -o check-nv21
fi
