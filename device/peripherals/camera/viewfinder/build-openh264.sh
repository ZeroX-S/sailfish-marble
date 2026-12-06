#!/bin/sh
# Build the encoder-only upstream GStreamer implementation against SFOS.
set -eu
cd /var/lib/marble-hadk/build-p10-camera-capture
root=$PWD/root
mkdir -p openh264-src openh264
out=$PWD/openh264
cd openh264-src
fetch() {
    if [ ! -r "$1" ]; then
        curl -fsSL --connect-timeout 10 --max-time 60 --retry 2 "$3/$1" -o "$1.part"
        mv "$1.part" "$1"
    fi
    printf '%s  %s\n' "$2" "$1" | sha256sum -c -
}
gst=https://raw.githubusercontent.com/GStreamer/gstreamer/1.28.6/subprojects/gst-plugins-bad/ext/openh264
fetch gstopenh264elements.h 56db6afb69ce0501ea56c77ca24587d9523775b72fbf8b642dfd9d4ce614623f "$gst"
fetch gstopenh264enc.cpp 6c5b4ba2664471400ab243ccb1e0249be30cb9397f0764c14f38aac28ac79e3b "$gst"
fetch gstopenh264enc.h 070cdb8968e947864d17ed875f006a4eb1165e7d65512ffe8f8955218b378563 "$gst"
ubuntu=https://ports.ubuntu.com/ubuntu-ports/pool/universe/o/openh264
runtime=libopenh264-7_2.4.1+dfsg-1_arm64.deb
headers=libopenh264-dev_2.4.1+dfsg-1_arm64.deb
fetch "$runtime" f52fec7317fedf0ce08ec7622ca62ce9ffa01aa76ca2f804e811d0b76b6f3941 "$ubuntu"
fetch "$headers" d91a9668940c384638be8a1c27afbe2cde2a5c98b968b67da2bad7c2eb07a49d "$ubuntu"
dpkg-deb -x "$runtime" deps
dpkg-deb -x "$headers" deps
: > config.h
set -- --sysroot="$root" -O2 -fPIC -I. -I"$root/usr/include/gstreamer-1.0" \
    -I"$root/usr/include/glib-2.0" -I"$root/usr/lib64/glib-2.0/include"
c++ "$@" -Ideps/usr/include -c gstopenh264enc.cpp -o encoder.o
cc "$@" -Wall -Wextra -Werror -c ../marbleh264.c -o plugin.o
c++ --sysroot="$root" -shared -L"$root/usr/lib64" -Ldeps/usr/lib/aarch64-linux-gnu \
    -Wl,-z,defs,-z,relro,-z,now -Wl,-rpath-link,"$root/usr/lib64:$root/lib64" \
    -Wl,-rpath,'$ORIGIN' encoder.o plugin.o -lopenh264 -lgstpbutils-1.0 -lgstvideo-1.0 \
    -lgstreamer-1.0 -lgobject-2.0 -lglib-2.0 -o "$out/libgstmarbleh264.so"
install -m 0644 deps/usr/lib/aarch64-linux-gnu/libopenh264.so.7 "$out/"
install -m 0644 deps/usr/share/doc/libopenh264-7/copyright "$out/openh264-copyright.txt"
sed -n '1,/^ \*\//p' gstopenh264enc.cpp > "$out/gstreamer-encoder-license.txt"
