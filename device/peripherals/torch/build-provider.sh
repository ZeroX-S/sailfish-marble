#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-peripherals-p1p2
up=/var/lib/marble-hadk/android-source/external/droidmedia/flashlight
sdk=/var/lib/marble-hadk/sfos-5322/rootfs
h=$PWD/headers/usr/include
libs=$PWD/fixture/usr/lib64
mkdir -p torch-build
cp "$up"/flashlightservice.cpp "$up"/flashlightservice.h "$up"/main.cpp torch-build/
cd torch-build
patch -p1 < ../sources/device/peripherals/torch/pm8350c-backend.patch
"$sdk/usr/lib64/qt5/bin/moc" flashlightservice.h -o moc.cpp
g++ -std=c++11 -fPIC -O2 -I"$h/qt5" -I"$h/qt5/QtCore" -I"$h/qt5/QtDBus" \
    -I"$h/resource/qt5" main.cpp flashlightservice.cpp moc.cpp ../sources/device/peripherals/torch/pm8350c-torch.cpp \
    -L"$libs" -Wl,-rpath-link,"$libs" -l:libresourceqt5.so.1 -l:libQt5DBus.so.5 \
    -l:libQt5Core.so.5 -o marble-flashlight
