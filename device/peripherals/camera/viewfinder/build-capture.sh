#!/bin/sh
# Build and seal the ARM64 bundle. Run from the repository root.
set -eu
v=device/peripherals/camera/viewfinder
p=work/builds/camera-capture-v3
w=/var/lib/marble-hadk/build-p10-camera-capture
mkdir -p "$p/evidence"
limactl shell marble-hadk -- sudo install -d -o "$(limactl shell marble-hadk -- id -u)" "$w"
COPYFILE_DISABLE=1 tar --no-xattrs -cf - -C "$v" build.sh prepare-sysroot.sh \
    build-openh264.sh marbleh264.c probe-camera-frame.c camera-wire.h camera-led.h marblecamsrc.c dispatch-camera.c check-camera-grant.c \
    marblevideobackend.h marblevideobackend.cpp marblevideobackend.json |
    limactl shell marble-hadk -- tar -xf - -C "$w"
limactl shell marble-hadk -- sudo sh -ec '
    cd /var/lib/marble-hadk/build-p10-camera-capture
    sh prepare-sysroot.sh
    sh build.sh
    sh build-openh264.sh
    for artifact in dispatch-camera check-camera-grant camera-frame-probe libgstmarblecamera.so libgstmarblevideobackend.so openh264/libgstmarbleh264.so openh264/libopenh264.so.7; do
        file "$artifact"
        readelf -h "$artifact" | grep "Machine:.*AArch64"
        readelf -l "$artifact" | grep "program interpreter:" || case "$artifact" in *.so|*.so.7) : ;; *) exit 1 ;; esac
        if [ "$artifact" = libgstmarblevideobackend.so ]; then readelf -d "$artifact" | grep "NEEDED"; fi
        sha256sum "$artifact"
    done
' > "$p/evidence/lima-build.txt" 2>&1 || { cat "$p/evidence/lima-build.txt"; exit 1; }
cat "$p/evidence/lima-build.txt"
sh "$v/stage.sh"
