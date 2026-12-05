#!/bin/sh
set -eu

source_root=/tmp/marble-camera-provider-build/sources
context_patch=/tmp/marble-camera-provider-build/platform/bluetooth/libgbinder-hidl-context.c.inc
create_hwbinder=/var/lib/marble-hadk/build-peripherals-p1p2/sources/device/peripherals/bluetooth/create-hwbinder.c
camera_source=${MARBLE_CAMERA_BUILD_SOURCE:-/var/lib/marble-hadk/build-camera-suspend/camera-source}
work=${MARBLE_CAMERA_BUILD_WORK:-/var/lib/marble-hadk/build-camera-suspend/provider-work}
output=${MARBLE_CAMERA_BUILD_OUTPUT:-/var/lib/marble-hadk/build-camera-suspend/camera}
toolroot=/var/lib/marble-hadk/build-camera-suspend/toolroot
android_source=/var/lib/marble-hadk/android-source
bionic=$android_source/prebuilts/runtime/mainline/runtime/sdk/android/arm64/lib

case "$work:$output" in /var/lib/marble-hadk/build-camera-suspend/*) ;; *) exit 2 ;; esac
test "$(git -c safe.directory="$source_root/libgbinder" -C "$source_root/libgbinder" rev-parse HEAD)" = \
    75bb35c210f705a8ecd767f341d6dfae5ed529b9
test "$(git -c safe.directory="$source_root/libglibutil" -C "$source_root/libglibutil" rev-parse HEAD)" = \
    200226596c201bb9e8a768284137c3ed33e2303f
test -s "$context_patch"
test -s "$create_hwbinder"
test -s "$bionic/crtbegin_dynamic.o"

rm -rf "$work"
rm -rf "$output/bin" "$output/lib"
mkdir -p "$work/libgbinder" "$work/libglibutil" "$output/bin" "$output/lib"
git -c safe.directory="$source_root/libgbinder" -C "$source_root/libgbinder" archive \
    75bb35c210f705a8ecd767f341d6dfae5ed529b9 | tar -x -C "$work/libgbinder"
git -c safe.directory="$source_root/libglibutil" -C "$source_root/libglibutil" archive \
    200226596c201bb9e8a768284137c3ed33e2303f | tar -x -C "$work/libglibutil"
cat "$context_patch" >> "$work/libgbinder/src/gbinder_driver.c"

PATH="$toolroot/usr/bin:$PATH"
export PATH
make -j4 -C "$work/libgbinder" LIBGLIBUTIL_PATH="$work/libglibutil" KEEP_SYMBOLS=1 release \
    > "$work/libgbinder-build.log" 2>&1

glib_cflags=$(pkg-config --cflags glib-2.0 gobject-2.0)
glib_libs=$(pkg-config --libs glib-2.0 gobject-2.0)
binder_includes="-I$work/libglibutil/include -I$work/libgbinder/include -I$work/libgbinder/src"
: > "$work/dependencies.log"
for name in probe-camera-hidl-services marble-camera-aidl-registry probe-camera-provider; do
    cc -O2 -Wall -Wextra -Werror $binder_includes $glib_cflags "$camera_source/$name.c" \
        "$work/libgbinder/build/release/libgbinder.a" \
        "$work/libglibutil/build/release/libglibutil.a" $glib_libs -o "$output/bin/$name"
    ldd "$output/bin/$name" >> "$work/dependencies.log"
done
if grep -Fq 'not found' "$work/dependencies.log"; then
    cat "$work/dependencies.log" >&2
    exit 1
fi
awk '$2 == "=>" && $3 ~ /^\// { print $3 } $1 ~ /^\/[^ ]*ld-linux/ { print $1 }' \
    "$work/dependencies.log" | sort -u | while IFS= read -r library; do
    name=$(basename "$library")
    cp -p "$library" "$output/lib/$name"
    chmod 0755 "$output/lib/$name"
done
test -x "$output/lib/ld-linux-aarch64.so.1"

cc -O2 -Wall -Wextra -Werror -static "$camera_source/camera-property-service.c" \
    -o "$output/bin/camera-property-service"
cc -O2 -Wall -Wextra -Werror -static "$create_hwbinder" -o "$output/bin/create-hwbinder"

cc -O2 -Wall -Wextra -Werror -fPIE -pie -nostdlib -fno-builtin \
    -fno-stack-protector -fno-omit-frame-pointer -mno-outline-atomics \
    -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0 -D_Nonnull= -D_Nullable= \
    '-D__INTRODUCED_IN(x)=' '-D__DEPRECATED_IN(x)=' \
    -I"$android_source/hardware/libhardware/include_all" \
    -I"$android_source/system/core/libsystem/include" \
    -I"$android_source/system/core/libcutils/include" \
    -I"$android_source/system/media/camera/include" \
    -I"$android_source/frameworks/native/libs/nativewindow/include" \
    -I"$android_source/frameworks/native/libs/arect/include" \
    "$bionic/crtbegin_dynamic.o" "$camera_source/probe-camera-frame.c" \
    -L"$bionic" -lc -ldl "$bionic/crtend_android.o" \
    -Wl,--dynamic-linker,/system/bin/bootstrap/linker64 \
    -o "$output/camera-frame-probe"

for name in probe-native-camera-kernel.sh probe-native-camera-provider.sh probe-camera-frames.sh \
    probe-native-camera-stage.sh probe-camera-frame-traced.sh; do
    test -r "$camera_source/$name"
    cp -p "$camera_source/$name" "$output/$name"
    chmod 0755 "$output/$name"
done
install -m 0644 "$camera_source/run-timeout.sh" "$output/"
if [ -r "$camera_source/receive-android-logdw.c" ]; then
    cc -O2 -Wall -Wextra -Werror -static "$camera_source/receive-android-logdw.c" \
        -o "$output/receive-android-logdw"
else
    cp -p "$camera_source/receive-android-logdw" "$output/receive-android-logdw"
    chmod 0755 "$output/receive-android-logdw"
fi

readelf -Ws "$output/camera-frame-probe" | grep ' UND ' > "$work/frame-undefined.txt"
cp -p "$work/frame-undefined.txt" "$output/evidence-frame-undefined.txt"
printf '%s\n' \
    'libgbinder=75bb35c210f705a8ecd767f341d6dfae5ed529b9' \
    'libglibutil=200226596c201bb9e8a768284137c3ed33e2303f' \
    'hidl_context=private-context-manager-patch' \
    'property_service=private-ram' \
    'hwservicemanager=custom-native-hidl-and-aidl' \
    > "$output/provider-inputs.txt"
printf 'marble_camera_provider_tools=ready|manager=minimal-native|property_service=private-ram|frame_probe=bionic\n'
