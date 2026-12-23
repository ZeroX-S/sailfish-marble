#!/bin/bash
set -euo pipefail
s=${1:?SFOS 5.3.0.26 sysroot}
l=$s/usr/lib64
i=$s/usr/include/qt5
g++ --sysroot="$s" -std=c++14 -fPIC -Wall -Wextra -Werror -Wno-deprecated-copy -O2 -fstack-protector-strong -Wl,-z,relro,-z,now -I"$i" -I"$i/QtCore" -I"$i/QtGui" -I"$i/QtMultimedia" -I"$i/QtNetwork" -o qt-player qt-player.cpp -L"$l" -Wl,-rpath-link,"$l" -Wl,-rpath-link,"$s/lib64" -lQt5Multimedia -lQt5Network -lQt5Gui -lQt5Core
readelf -d qt-player |grep NEEDED
