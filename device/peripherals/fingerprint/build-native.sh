#!/bin/sh
# Lima guest, native ARM64. Use the cached upstream source commits of libgbinder.
set -eu
w=/var/lib/marble-hadk/build-fingerprint
archive=/tmp/marble-camera-provider-build
cd "$w"
mkdir -p libs bin
for spec in libgbinder:75bb35c210f705a8ecd767f341d6dfae5ed529b9 libglibutil:200226596c201bb9e8a768284137c3ed33e2303f; do
    lib=${spec%:*}
    mkdir -p "libs/$lib"
    git -c safe.directory="$archive/sources/$lib" -C "$archive/sources/$lib" archive "${spec#*:}" >tmp/source.tar
    tar -C "libs/$lib" -xf tmp/source.tar
done
cat "$archive/platform/bluetooth/libgbinder-hidl-context.c.inc" >>libs/libgbinder/src/gbinder_driver.c
PATH=/tmp/marble-sol-hal/hostbin:$PATH
export PATH
make -C libs/libgbinder -j3 LIBGLIBUTIL_PATH="$PWD/libs/libglibutil" KEEP_SYMBOLS=1 release
for binary in servicemanager probe-fp-aidl; do
    cc -static -O2 -Wall -Wextra -Werror -Ilibs/libgbinder/src -Ilibs/libgbinder/include -Ilibs/libglibutil/include \
        $(pkg-config --cflags glib-2.0 gobject-2.0) "src/$binary.c" libs/libgbinder/build/release/libgbinder.a \
        libs/libglibutil/build/release/libglibutil.a $(pkg-config --libs --static gobject-2.0 glib-2.0) -o "bin/$binary"
done
for binary in fp-runtime property-service; do
    cc -static -O2 -Wall -Wextra -Werror "src/$binary.c" -o "bin/$binary"
done
python3 src/ota-closure.py ota >bin/OTA-SHA256SUMS
python3 src/properties.py ota/vendor/build.prop bin/hal.properties
(cd ota/modem; sha256sum image/gfmar.mdt image/gfmar.b*) >bin/FW-SHA256SUMS
cp src/ld.config.txt bin/
for binary in servicemanager probe-fp-aidl fp-runtime property-service; do
    strip "bin/$binary"
    file "bin/$binary"
    if readelf -l "bin/$binary" | grep -q INTERP; then exit 1; fi
done
