#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-p10-camera-capture
r=$PWD/root
c++ --sysroot="$r" -B"$r/usr/lib64/" -fPIC -std=c++11 -I"$r/usr/include/qt5" \
    -I"$r/usr/include/qt5/QtCore" -I"$r/usr/include/qt5/QtMultimedia" -I"$r/usr/include/qt5/QtQml" \
    -L"$r/usr/lib64" -Wl,-rpath-link,"$r/usr/lib64:$r/lib64:$r/marble-gpu/lib" \
    verify/qt-camera-check.cpp -lQt5Core -lQt5Multimedia -lQt5Qml -o root/usr/bin/marble-qt-check
cc --sysroot="$r" -B"$r/usr/lib64/" -I"$r/usr/include/glib-2.0" -I"$r/usr/lib64/glib-2.0/include" \
    -I"$r/usr/include/gstreamer-1.0" -L"$r/usr/lib64" -Wl,-rpath-link,"$r/usr/lib64:$r/lib64" \
    verify/camerabin-check.c -lgstreamer-1.0 -lglib-2.0 -lgobject-2.0 -o root/usr/bin/marble-still-check
c++ --sysroot="$r" -B"$r/usr/lib64/" -fPIC -std=c++11 -I"$r/usr/include/qt5" \
    -I"$r/usr/include/qt5/QtCore" -I"$r/usr/include/qt5/QtMultimedia" -I"$r/usr/include/qt5/QtGui" \
    -L"$r/usr/lib64" -Wl,-rpath-link,"$r/usr/lib64:$r/lib64:$r/marble-gpu/lib" \
    verify/qt-surface-check.cpp -lQt5Core -lQt5Multimedia -lQt5Gui -o root/usr/bin/marble-surface-check
cc -Os -static verify/focus-fixture.c -o root/focus-fixture
c++ --sysroot="$r" -B"$r/usr/lib64/" -fPIC -std=c++11 -I"$r/usr/include/qt5" \
    -I"$r/usr/include/qt5/QtCore" -I"$r/usr/include/qt5/QtGui" -L"$r/usr/lib64" \
    -Wl,-rpath-link,"$r/usr/lib64:$r/lib64:$r/marble-gpu/lib" \
    verify/check-display.cpp -lQt5Core -lQt5Gui -o root/check-display
/var/lib/marble-hadk/sfos-5322/rootfs/usr/lib64/qt5/bin/moc verify/playback-check.cpp -o playback-check.moc
c++ --sysroot="$r" -B"$r/usr/lib64/" -fPIC -std=c++11 -I. -I"$r/usr/include/qt5" \
    -I"$r/usr/include/qt5/QtCore" -I"$r/usr/include/qt5/QtGui" -I"$r/usr/include/qt5/QtQml" \
    -I"$r/usr/include/qt5/QtMultimedia" \
    -L"$r/usr/lib64" -Wl,-rpath-link,"$r/usr/lib64:$r/lib64:$r/marble-gpu/lib" \
    verify/playback-check.cpp -lQt5Core -lQt5Gui -lQt5Qml -lQt5Multimedia -o root/usr/bin/marble-playback-check
cc --sysroot="$r" -B"$r/usr/lib64/" -O2 -Wall -Wextra -Werror \
    verify/probe-modes.c -o root/probe-modes
