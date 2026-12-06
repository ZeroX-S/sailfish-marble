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
