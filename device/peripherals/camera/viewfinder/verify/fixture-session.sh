#!/bin/sh
# HVF fixture worker, selected with a guest-only unit drop-in. Port code and
# authorization use the installed binaries. Only the Android mount setup differs.
set -eu
install -m 0500 /usr/libexec/marble-camera-viewfinder-v2/camera/camera-frame-probe /fixture-android/probe
exec env LD_LIBRARY_PATH=/vendor/lib64:/system/lib64/bootstrap MARBLE_CAMERA_DAEMON=1 \
    chroot /fixture-android /system/bin/bootstrap/linker64 /probe
