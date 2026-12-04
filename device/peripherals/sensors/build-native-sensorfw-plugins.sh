#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
sensorfw=$(realpath "${1:?sensorfw 0.15.3 source checkout required}")
qt=$(realpath "${2:?Qt 5.6.3 git61 source checkout required}")
headers=$(realpath "${3:?Sailfish Qt include directory required}")
runtime=$(realpath "${4:?Sailfish 5.3.0.22 runtime root required}")
output=$(realpath -m "${5:?new plugin output directory required}")
[[ $(uname -m) == aarch64 ]]
grep -Fxq VERSION_ID=5.3.0.22 "$runtime/etc/sailfish-release"
[[ $(git -C "$qt" rev-parse HEAD) == 231e11b5870dd3f86a7132849a58c6e352d3a922 ]]

build=$(mktemp -d)
trap 'find "$build" -depth -delete' EXIT
source=$build/source
mkdir "$source"
git -C "$sensorfw" archive d4a92ec2ece63b583154adb292cb378e443baf45 | tar -x -C "$source"
git -C "$source" apply "$platform/sensorfw-als-first-sample.patch" "$platform/sensorfw-proximity-state.patch" \
    "$platform/sensorfw-vector-initial-state.patch"
perl "$qt/bin/syncqt.pl" -quiet -outdir "$build" -version 5.6.3 "$qt"
printf '#include <QtCore/QtCore>\n' > "$build/include/QtDBus/QtDBusDepends"

includes=(-I"$headers" -I"$headers/QtCore" -I"$build/include" -I"$build/include/QtDBus"
    -I"$source" -I"$source/core" -I"$source/include" -I"$source/datatypes" -I"$source/qt-api")
moc_tool=$(realpath "$headers/../../lib64/qt5/bin/moc")
moc=("$runtime/lib/ld-linux-aarch64.so.1" --library-path "$runtime/lib64:$runtime/usr/lib64"
    "$moc_tool")

mkdir "$build/libs"
for library in libsensorfw-qt5.so.0 libsensordatatypes-qt5.so.1 libQt5DBus.so.5 libQt5Core.so.5; do
    ln -s "$(realpath "$runtime/usr/lib64/$library")" "$build/libs/$library"
done
build_plugin() {
    local plugin=$source/$1 name=$2 header
    shift 2
    mkdir "$build/$name"
    for header in "$@"; do
        "${moc[@]}" -DQT_NO_DEBUG -DQT_PLUGIN "${includes[@]}" -I"$plugin" "$plugin/$header.h" \
            -o "$build/$name/moc_$header.cpp"
    done
    g++ -std=c++11 -fPIC -shared -O2 -DQT_NO_DEBUG -DQT_PLUGIN "${includes[@]}" -I"$plugin" \
        "$plugin/"*.cpp "$build/$name/"moc_*.cpp -Wl,-z,defs -Wl,-rpath-link,"$runtime/usr/lib64" -L"$build/libs" \
        -l:libsensorfw-qt5.so.0 -l:libsensordatatypes-qt5.so.1 -l:libQt5DBus.so.5 -l:libQt5Core.so.5 \
        -o "$build/lib$name-qt5.so"
}

build_plugin sensors/alssensor alssensor alssensor alssensor_a alsplugin
build_plugin sensors/proximitysensor proximitysensor proximitysensor proximitysensor_a proximityplugin
build_plugin adaptors/proximityadaptor-evdev proximityadaptor-evdev proximityadaptor-evdev proximityadaptor-evdevplugin
build_plugin adaptors/accelerometeradaptor accelerometeradaptor accelerometeradaptor accelerometeradaptorplugin
build_plugin adaptors/gyroscopeadaptor-evdev gyroadaptor-evdev gyroevdevadaptor gyroadaptor-evdevplugin
build_plugin adaptors/magnetometeradaptor-evdev magnetometeradaptor-evdev magnetometerevdevadaptor magnetometeradaptor-evdevplugin
mkdir "$output"
install -m 0755 "$build/"lib*-qt5.so "$output/"
(cd "$output" && sha256sum lib*-qt5.so > SHA256SUMS)
