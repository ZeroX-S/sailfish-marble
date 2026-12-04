#!/bin/sh
# Run from the Worker 5B Lima directory. src contains this directory and
# the unchanged v1 sources in src/base. All build output stays in this tree.
set -eu
test "$(pwd -P)" = /var/lib/marble-hadk/build-fingerprint-v2
export TMPDIR=$PWD/tmp
mkdir -p "$TMPDIR" bin evidence
libs=../build-fingerprint/libs
for binary in hwmanager servicemanager gatekeeper gk-test; do
    cc -static -O2 -Wall -Wextra -Werror -I"$libs/libgbinder/src" -I"$libs/libgbinder/include" -I"$libs/libglibutil/include" \
        $(pkg-config --cflags glib-2.0 gobject-2.0) "src/$binary.c" "$libs/libgbinder/build/release/libgbinder.a" \
        "$libs/libglibutil/build/release/libglibutil.a" $(pkg-config --libs --static gobject-2.0 glib-2.0) -o "bin/$binary"
done
for binary in fp-runtime startup-log property-service; do
    cc -static -O2 -Wall -Wextra -Werror "src/$binary.c" -o "bin/$binary"
done
for binary in hwmanager servicemanager gatekeeper fp-runtime startup-log property-service gk-test; do
    strip "bin/$binary"
    file "bin/$binary"
    if readelf -l "bin/$binary" | grep -q INTERP; then exit 1; fi
done
cp ../build-fingerprint/bin/probe-fp-aidl bin/
sudo python3 src/ota-closure.py ota >bin/OTA-SHA256SUMS
sudo python3 src/properties.py ota/vendor/build.prop bin/hal.properties
(cd ota/firmware_mnt && sha256sum image/gfmar.mdt image/gfmar.b*) >bin/FW-SHA256SUMS
cp src/ld.config.txt src/run-hal bin/
