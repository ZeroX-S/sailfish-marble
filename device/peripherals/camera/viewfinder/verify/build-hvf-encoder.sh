#!/bin/sh
# The stock SFOS libavcodec lacks H.264 encoding. The disposable HVF codec
# broker uses a private, version-matched build with a low-delay libx264 encoder.
set -eu
cd /var/lib/marble-hadk/build-p10-camera-capture
dest=$PWD/root/opt/capture-codec-fixture
mkdir -p codec-scratch "$dest"
cd codec-scratch
archive=ffmpeg-8.1.2.tar.xz
if [ ! -r "$archive" ]; then
    curl -fsSL --retry 2 --max-time 90 "https://ffmpeg.org/releases/$archive" -o "$archive.part"
    mv "$archive.part" "$archive"
fi
printf '%s  %s\n' 464beb5e7bf0c311e68b45ae2f04e9cc2af88851abb4082231742a74d97b524c "$archive" | sha256sum -c -
package() {
    name=$1
    version=$2
    checksum=$3
    set -- "$name"_*.deb
    if [ ! -f "$1" ]; then
        apt-get download "$name=$version"
        set -- "$name"_*.deb
    fi
    test "$#" -eq 1
    printf '%s  %s\n' "$checksum" "$1" | sha256sum -c -
    dpkg-deb -x "$1" deps
}
package libx264-dev '2:0.164.3108+git31e19f9-1' 213534d13ff7afd55155ae022d972faa6d2c343fcebb1e4517f37d7193b1b6d0
package libx264-164 '2:0.164.3108+git31e19f9-1' 3c39d6d99faab1bc07178f0ad64512e8c7301329d24458d7538a28890fd044a2
if ! command -v make >/dev/null; then
    set -- make_*.deb
    if [ ! -f "$1" ]; then apt-get download make; set -- make_*.deb; fi
    dpkg-deb -x "$1" deps
fi
deps=$PWD/deps
export PATH="$deps/usr/bin:$PATH"
if [ ! -d ffmpeg-8.1.2 ]; then tar -xf "$archive"; fi
cd ffmpeg-8.1.2
sed -i '/OFFSET(preset)/s/"medium"/"ultrafast"/; /OFFSET(tune)/s/{ 0 }/{ .str = "zerolatency" }/' libavcodec/libx264.c
if [ ! -r ffbuild/config.mak ]; then
    PKG_CONFIG_LIBDIR="$deps/usr/lib/aarch64-linux-gnu/pkgconfig" \
    PKG_CONFIG_SYSROOT_DIR="$deps" LD_LIBRARY_PATH="$deps/usr/lib/aarch64-linux-gnu" \
        ./configure --disable-autodetect --disable-programs --disable-doc --disable-network \
        --disable-everything --disable-avdevice --disable-avformat --disable-avfilter \
        --disable-static --enable-shared --enable-gpl --enable-libx264 --enable-encoder=libx264,aac
fi
make -j4 libavcodec/libavcodec.so
install -m 0755 libavcodec/libavcodec.so.62 "$dest/"
strip --strip-unneeded "$dest/libavcodec.so.62"
install -m 0755 "$deps/usr/lib/aarch64-linux-gnu/libx264.so.164" "$dest/"
sha256sum "$dest"/*
