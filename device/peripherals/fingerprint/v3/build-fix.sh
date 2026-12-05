#!/bin/bash
# Run inside the isolated Lima build directory with the repository fingerprint sources in src/.
set -eu -o pipefail
src=src/device/peripherals/fingerprint/v3
libs=../build-fingerprint/libs
ota=../build-modem-gnss-v2/ota
android=../android-source
mkdir -p bin
build_binder() {
    local source=$1
    shift
    cc -static -O2 -Wall -Wextra -Werror -I"$libs/libgbinder/include" -I"$libs/libgbinder/src" \
        -I"$libs/libglibutil/include" $(pkg-config --cflags glib-2.0 gobject-2.0) \
        "$@" "$src/$source.c" "$libs/libgbinder/build/release/libgbinder.a" \
        "$libs/libglibutil/build/release/libglibutil.a" $(pkg-config --libs --static gobject-2.0 glib-2.0) -o "bin/${source##*/}"
}
for name in gatekeeper keymint-init qemu/keymint-oracle qemu/gk-oracle qemu/wire-check; do
    build_binder "$name"
done
build_binder ../v2/servicemanager -DMARBLE_KEYMINT
for name in fp-runtime startup-log gatekeeper-status; do
    cc -static -O2 -Wall -Wextra -Werror "$src/$name.c" -o "bin/$name"
done
cc -O2 -Wall -Wextra -Werror $(pkg-config --cflags gio-2.0) "$src/qemu/fpd-client.c" $(pkg-config --libs gio-2.0) -o bin/fpd-client
cc -fPIC -shared -O2 -Wall -Wextra -Werror -nostdlib -fno-stack-protector \
    -I"$android/hardware/libhardware/include_all" -I"$android/system/core/libcutils/include" \
    -I"$android/system/core/libsystem/include" "$src/qemu/fp-oracle.c" "$ota/vendor/lib64/libcrypto.so" \
    "$ota/system/system/lib64/bootstrap/libc.so" -o bin/fp-oracle.so
binaries=(bin/{fp-runtime,startup-log,gatekeeper-status,gatekeeper,servicemanager,keymint-init,keymint-oracle,gk-oracle,wire-check,fpd-client,fp-oracle.so})
strip "${binaries[@]}"
file "${binaries[@]}"
