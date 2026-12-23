#!/bin/sh
set -eu

if [ "$#" -ne 4 ]; then
    printf 'Usage: %s V9_VIEWFINDER SAILFISH_DEV_SYSROOT DROIDMEDIA_HEADERS NEW_OUTPUT\n' "$0" >&2
    exit 2
fi
[ "$(uname -s):$(uname -m)" = Linux:aarch64 ]
v9=$(realpath "$1")
sysroot=$(realpath "$2")
droid_headers=$(realpath "$3")
parent=$(cd -- "$(dirname -- "$4")" && pwd -P)
output=$parent/$(basename -- "$4")
[ ! -e "$output" ] && [ ! -L "$output" ]
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
build=$(mktemp -d "$parent/.marble-native-camera.XXXXXX")
trap 'rm -rf -- "$build"' EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$build/payload/plugins"
cp "$v9/camera-wire.h" "$v9/marblecamsrc.c" "$build"
cd "$build"
patch -p1 --batch --fuzz=0 < "$here/one-rear-camera.patch"

cc -std=gnu11 -O2 -Wall -Wextra -Werror -static -I"$build" \
    "$here/worker.c" "$here/capture-v4l2.c" "$here/raw10-nv12.c" \
    -o payload/marble-native-camera-worker
set -- --sysroot="$sysroot" -B"$sysroot/usr/lib64/" -O2 -Wall -Wextra -Werror \
    -I"$sysroot/usr/include/glib-2.0" -I"$sysroot/usr/lib64/glib-2.0/include" \
    -L"$sysroot/usr/lib64" -Wl,-z,relro,-z,now \
    -Wl,-rpath-link,"$sysroot/usr/lib64:$sysroot/lib64"
cc "$@" -shared -fPIC -Wl,-z,defs -I"$sysroot/usr/include/gstreamer-1.0" \
    -I"$droid_headers" marblecamsrc.c -lgstbasecamerabinsrc-1.0 -lgstphotography-1.0 \
    -lgstvideo-1.0 -lgstbase-1.0 -lgstreamer-1.0 -lgobject-2.0 -lglib-2.0 -ldl \
    -o payload/plugins/libgstmarblecamera.so
cc "$@" "$v9/dispatch-camera.c" -o payload/dispatch-camera
cc "$@" "$v9/check-camera-grant.c" -lgio-2.0 -lgobject-2.0 -lglib-2.0 \
    -o payload/check-camera-grant
install -m 0755 "$here/serve.sh" "$here/stage-ram-camera.sh" payload/
install -m 0644 "$here/marble-native-camera.socket" "$here/marble-native-camera.service" "$here/camera.env" payload/
{
    printf 'camera_backend=qcom-camss\npixel_format=V4L2_PIX_FMT_SRGGB10P\n'
    (cd "$v9"; sha256sum camera-wire.h marblecamsrc.c dispatch-camera.c check-camera-grant.c camera-led.h)
} > payload/SOURCE
(
    cd payload
    sha256sum SOURCE marble-native-camera-worker dispatch-camera check-camera-grant serve.sh stage-ram-camera.sh \
        marble-native-camera.socket marble-native-camera.service camera.env \
        plugins/libgstmarblecamera.so > "$build/SHA256SUMS"
    mv "$build/SHA256SUMS" SHA256SUMS
    sha256sum -c SHA256SUMS
)
[ ! -e "$output" ] && [ ! -L "$output" ]
mv -T "$build/payload" "$output"
printf 'marble_native_camera_payload=ready|output=%s\n' "$output"
