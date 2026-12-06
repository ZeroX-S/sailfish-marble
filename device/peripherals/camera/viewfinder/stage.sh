#!/bin/sh
# Run from the repo root on macOS after building in Lima.
set -eu
v=device/peripherals/camera/viewfinder
w=/var/lib/marble-hadk/build-p10-camera-capture
p=work/builds/camera-capture-v3
old=work/builds/camera-viewfinder-v2
mkdir -p "$p/camera/openh264" "$p/integration"
cp -R "$old/camera/runtime" "$p/camera/"
cp "$old/camera/probe-native-camera-stage.sh" "$p/camera/"
for name in probe-camera-frames.sh probe-camera-frame-safe.sh probe-camera-frame-traced.sh check-capture.sh serve.sh vendor.sha256; do
    cp "$v/$name" "$p/camera/"
done
printf 'camera-capture-v3\n' > "$p/camera/viewfinder.release"
cp "$v"/80-marble-camera.conf "$v"/marble-camera-hal.service "$v"/marble-camera-hal.socket "$p/integration/"
cp "$v/install-capture.sh" "$v/rollback-capture.sh" "$p/"
for file in dispatch-camera camera-frame-probe check-camera-grant; do
    limactl copy "marble-hadk:$w/$file" "$p/camera/"
done
for name in libgstmarblecamera.so libgstmarblevideobackend.so; do
    limactl copy "marble-hadk:$w/$name" "$p/integration/"
done
for file in libgstmarbleh264.so libopenh264.so.7 openh264-copyright.txt gstreamer-encoder-license.txt; do
    limactl copy "marble-hadk:$w/openh264/$file" "$p/camera/openh264/"
done
chmod 0755 "$p"/camera/*.sh "$p"/camera/dispatch-camera "$p"/camera/check-camera-grant "$p"/camera/camera-frame-probe
(cd "$p/camera" && shasum -a 256 *.sh dispatch-camera camera-frame-probe check-camera-grant vendor.sha256 viewfinder.release openh264/* > SHA256SUMS)
(
    cd "$p"
    { find camera integration -type f; printf '%s\n' install-capture.sh rollback-capture.sh; } |
        LC_ALL=C sort | xargs shasum -a 256 > SHA256SUMS
    shasum -a 256 -c SHA256SUMS >/dev/null
)
