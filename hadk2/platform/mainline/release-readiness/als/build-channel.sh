#!/bin/bash
set -euo pipefail
s=${1:?Sailfish aarch64 sysroot with matching Qt and moc}
[ "$(uname -m)" = aarch64 ]
base=$PWD
qt=$s/usr/include/qt5
lib=$s/usr/lib64
printf '%s  %s\n' \
  c70338f803a49e6fdf2c3fb245d93f79f98330ba821751d7c03b9708bb7dcae3 "$lib/libsensorfw-qt5.so.0" \
  c74c5b4759dc8091dc1004bd66fb72b543bce37a44c9b27da64a43efe71f3aba "$lib/libsensordatatypes-qt5.so.1" \
  32e86e36441b9f02e29e2afc7545286acbd5ec51a199ced2bc77f417745bc380 "$lib/libQt5Core.so.5" \
  fed542d0a1904ad9a2631cad972d6ed7ef5f8719f764c69efbc56ce8e944a83b "$lib/libQt5DBus.so.5" |sha256sum -c -
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
cd "$build"
tar -xf "$base/sensorfw.tar"
python3 "$base/fix-channel.py"
plugin=sensors/alssensor
includes=(-I"$qt" -I"$qt/QtCore" -I"$qt/QtDBus" -I. -Icore -Iinclude -Idatatypes -Iqt-api -I"$plugin")
for h in alssensor alssensor_a alsplugin;do
 "$s/lib/ld-linux-aarch64.so.1" --library-path "$s/lib64:$lib" "$lib/qt5/bin/moc" -DQT_NO_DEBUG -DQT_PLUGIN "${includes[@]}" "$plugin/$h.h" -o "moc_$h.cpp"
done
mkdir link
for f in libsensorfw-qt5.so.0 libsensordatatypes-qt5.so.1 libQt5DBus.so.5 libQt5Core.so.5;do ln -s "$lib/$f" "link/$f";done
g++ -std=c++11 -fPIC -shared -O2 -DQT_NO_DEBUG -DQT_PLUGIN "${includes[@]}" "$plugin/"*.cpp moc_*.cpp -Wl,-z,defs,-z,relro,-z,now -Wl,-rpath-link,"$lib" -L"$PWD/link" -l:libsensorfw-qt5.so.0 -l:libsensordatatypes-qt5.so.1 -l:libQt5DBus.so.5 -l:libQt5Core.so.5 -o "$base/libalssensor-qt5.so"
cd "$base"
sha256sum libalssensor-qt5.so
readelf -d libalssensor-qt5.so |grep NEEDED
