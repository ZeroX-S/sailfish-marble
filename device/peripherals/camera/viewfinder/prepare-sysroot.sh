#!/bin/sh
# Run as root in marble-hadk. The v2 release sysroot is read-only input.
set -eu
base=/var/lib/marble-hadk
cd "$base/build-p10-camera-capture"
if [ ! -d root ]; then
    cp -a --reflink=auto "$base/build-camera-viewfinder/root" root
fi
grep -Fxq ID=sailfishos root/etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.22 root/etc/sailfish-release
fn=gstreamer1.0-plugins-bad-devel-1.28.6+git1-1.15.3.jolla.aarch64.rpm
sum=61f1ef0e04723b509e0d3c9b028a92ecc43f29b3dbf30eb664ea66e92b12733a
if [ ! -r "$fn" ]; then
    curl -fLsS --connect-timeout 10 --max-time 90 --retry 2 \
        "https://releases.jolla.com/releases/5.3.0.22/jolla/aarch64/oss/aarch64/$fn" -o "$fn.part"
    mv "$fn.part" "$fn"
fi
printf '%s  %s\n' "$sum" "$fn" | sha256sum -c -
if [ ! -f root/usr/include/gstreamer-1.0/gst/basecamerabinsrc/gstbasecamerasrc.h ]; then
    chroot root /usr/bin/rpm2cpio < "$fn" > photography.cpio
    (cd root && cpio -idmu --quiet --no-absolute-filenames < ../photography.cpio)
    rm photography.cpio
fi

# Extract development headers only. The sysroot doubles as the HVF rootfs.
extract_headers() {
    rpm=$1
    checksum=$2
    header=$3
    shift 3
    if [ ! -r "$rpm" ]; then
        curl -fLsS --connect-timeout 10 --max-time 90 --retry 2 \
            "https://releases.jolla.com/releases/5.3.0.22/jolla/aarch64/oss/aarch64/$rpm" -o "$rpm.part"
        mv "$rpm.part" "$rpm"
    fi
    printf '%s  %s\n' "$checksum" "$rpm" | sha256sum -c -
    if [ ! -r "root/usr/include/$header" ]; then
        chroot root /usr/bin/rpm2cpio < "$rpm" > development.cpio
        (cd root && cpio -idmu --quiet --no-absolute-filenames "$@" < ../development.cpio)
        rm development.cpio
    fi
    test -r "root/usr/include/$header"
}
extract_headers qt5-qtdeclarative-qtquick-devel-5.6.3+git28-1.9.5.jolla.aarch64.rpm \
    a752f070550d2cfc80fee9bbf22fd2d15b1a831bcabd0f9fec98bae3262970d9 \
    qt5/QtQuick/qquickitem.h './usr/include/qt5/QtQuick/*'
extract_headers mesa-llvmpipe-libGLESv2-devel-25.1.9+git1-1.10.1.jolla.aarch64.rpm \
    1daf1f96b20f83b24c3fde486b746c0fe65b497c4351f24038bcd72a860ad68f \
    GLES3/gl31.h './usr/include/GLES2/*' './usr/include/GLES3/*'
extract_headers mesa-llvmpipe-libEGL-devel-25.1.9+git1-1.10.1.jolla.aarch64.rpm \
    abd0628ed157dde09e5ae84b8ed402d53529971d5ce6a16d0505f19009640930 \
    KHR/khrplatform.h './usr/include/KHR/*'
