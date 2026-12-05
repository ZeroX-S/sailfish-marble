#!/bin/sh
# Run in Lima after staging this repository's media and systemd directories.
set -eu
base=/var/lib/marble-hadk
work=${DROIDMEDIA_SDK_DIR:-$base/build-droidmedia-v1}
source=${DROIDMEDIA_SOURCE:-$work/device/peripherals/media/droidmedia}
headers=$work/exact-droidmedia/usr/include/droidmedia
stock=$work/rootfs/usr/lib64
ffmpeg=$work/ffmpeg-headers/usr/include
output=${DROIDMEDIA_OUTPUT:-$work/native-codec}
mkdir -p "$output"
cd "$source"
cc -std=gnu11 -O2 -Wall -Wextra -Werror -Icodec -Ividc -I"$ffmpeg" \
    codec/wire.c codec/broker.c codec/software.c codec/hardware.c vidc/vidc.c vidc/dmabuf.c \
    -Wl,-rpath-link,"$stock" "$stock/libavcodec.so.62" "$stock/libavutil.so.60" \
    "$stock/libswresample.so.6" "$stock/libswscale.so.9" -o "$output/codec-broker"
cc -std=gnu11 -O2 -Wall -Wextra -Werror -fPIC -shared -Icodec -I"$headers" -pthread \
    codec/wire.c abi/codec-client.c abi/unavailable-camera.c abi/graphics-unavailable.c \
    -Wl,-z,defs,-soname,libdroidmedia.so,--version-script=abi/droidmedia.exports \
    -o "$output/libdroidmedia.so"
cc -std=gnu11 -O2 -Wall -Wextra -Werror -fPIC -shared -pthread abi/hybris-loader.c \
    -Wl,-z,defs,-soname,libhybris-common.so.1,--version-script=abi/hybris.exports \
    -ldl -o "$output/libhybris-common.so.1"

rpmroot=$work/codec-rpmroot
if ! [ -d "$rpmroot" ]; then
    cp -a --reflink=auto "$base/build-peripherals-p1p2/rpmroot" "$rpmroot"
fi
topdir=${DROIDMEDIA_RPMBUILD:-/codec-rpmbuild}
build=$rpmroot$topdir
mkdir -p "$build/SOURCES"
install -m 644 "$source"/packaging/*.spec "$build/"
install "$output"/libdroidmedia.so "$output"/libhybris-common.so.1 "$output"/codec-broker "$build/SOURCES/"
units=${DROIDMEDIA_UNITS:-$work/systemd/marble-droidmedia}
install -m 644 "$units"/marble-droidmedia-codec.* \
    "$units"/marble-droidmedia-codec@.service \
    "$source/packaging/gstdroidcodec.conf" "$build/SOURCES/"
for spec in marble-droidmedia mock-harbour-silisili; do
    chroot "$rpmroot" /usr/bin/rpmbuild -bb --define "_topdir $topdir" \
        --define '_build_id_links none' --define '__os_install_post %{nil}' --define 'debug_package %{nil}' \
        --define '_unitdir /usr/lib/systemd/system' "$topdir/$spec.spec"
done
install -m 644 "$build"/RPMS/aarch64/marble-droidmedia-0.20260902.0-3.marble1.aarch64.rpm \
    "$build"/RPMS/noarch/worker9a-mock-harbour-silisili-*.rpm "$output/"
