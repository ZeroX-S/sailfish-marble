#!/bin/sh
# Run in the Lima build workspace with the release SDK headers and audited RPM.
set -eu
work=${DROIDMEDIA_SDK_DIR:-/var/lib/marble-hadk/build-droidmedia-v1}
source=${DROIDMEDIA_SOURCE:-$work/device/peripherals/media/droidmedia}
root=$work/rootfs
stock=$root/usr/lib64
output=${DROIDMEDIA_OUTPUT:-$work/native-codec}
rpmroot=$work/codec-rpmroot
topdir=${DROIDMEDIA_RPMBUILD:-/codec-rpmbuild}
build=$rpmroot$topdir
cd "$source"
cc -std=gnu11 -O2 -Wall -Wextra -Werror -fPIC -shared -fvisibility=hidden \
    -Icodec -Igstreamer -I"$root/usr/include/gstreamer-1.0" \
    -I"$root/usr/include/glib-2.0" -I"$stock/glib-2.0/include" \
    gstreamer/plugin.c gstreamer/native.c gstreamer/video.c gstreamer/audio.c codec/wire.c \
    -Wl,-z,defs,-soname,libgstdroid.so,-rpath-link,"$stock" \
    "$stock/libgstreamer-1.0.so.0" "$stock/libgstvideo-1.0.so.0" "$stock/libgstaudio-1.0.so.0" \
    "$stock/libgobject-2.0.so.0" "$stock/libglib-2.0.so.0" -o "$output/libgstdroid.so"

# Preserve the exact release support DSO and SONAME for consumers of its public ABI.
# It is not linked into the Marble plug-in and registers no GStreamer features.
(
    cd "$work"
    printf '%s  %s\n' 7002b636015d08d5601a14a3242f6291b6a0e3881d3fb75db2fb04a2b32cbf72 \
        gstreamer1.0-droid-0.20260928.0-1.11.1.jolla.aarch64.rpm | sha256sum -c -
)
mkdir -p "$build/SOURCES"
cp "$source/packaging/gstreamer1.0-droid.spec" "$build/"
install "$output/libgstdroid.so" "$work/extracted/usr/lib64/libgstdroid-1.0.so.1.0.0" "$build/SOURCES/"
install -m 644 "$work"/extracted/usr/share/licenses/gstreamer1.0-droid*/COPYING "$build/SOURCES/"
chroot "$rpmroot" /usr/bin/rpmbuild -bb --define "_topdir $topdir" \
    --define '_build_id_links none' --define '__os_install_post %{nil}' --define 'debug_package %{nil}' \
    "$topdir/gstreamer1.0-droid.spec"
install -m 644 "$build/RPMS/aarch64/gstreamer1.0-droid-0.20260928.0-2.marble1.aarch64.rpm" "$output/"
