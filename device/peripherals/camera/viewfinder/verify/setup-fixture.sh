#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-p10-camera-capture
a=../android-source
b=$a/prebuilts/runtime/mainline/runtime/sdk/android/arm64/lib
r=root/fixture-android
rm -f "$r/cold-start" "$r/render-scene"
mkdir -p "$r/vendor/lib64/hw" "$r/system/lib64/bootstrap" "$r/system/bin/bootstrap" "$r/dev"
slot=../build-modem-gnss-v2/ota/system/system
cp "$slot/bin/bootstrap/linker64" "$r/system/bin/bootstrap/"
for lib in libc.so libdl.so; do cp "$slot/lib64/bootstrap/$lib" "$r/system/lib64/bootstrap/"; done
cc -shared -fPIC -nostdlib -fno-stack-protector -fno-builtin -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0 \
    -D_Nonnull= -D_Nullable= '-D__INTRODUCED_IN(x)=' '-D__DEPRECATED_IN(x)=' \
    -I"$a/hardware/libhardware/include_all" -I"$a/system/core/libsystem/include" \
    -I"$a/system/core/libcutils/include" -I"$a/system/media/camera/include" \
    -I"$a/frameworks/native/libs/nativewindow/include" -I"$a/frameworks/native/libs/arect/include" \
    verify/fixture-hal.c -L"$b" -lc -o "$r/vendor/lib64/hw/camera.xiaomi.so"
for lib in libnativewindow.so libcamera_metadata.so; do ln -sf hw/camera.xiaomi.so "$r/vendor/lib64/$lib"; done
[ -c "$r/dev/null" ] || mknod "$r/dev/null" c 1 3
cp camera-frame-probe "$r/probe"
install -m 755 verify/fixture-session.sh root/fixture-session
