#!/bin/sh
# HVF fixture worker, selected with a guest-only unit drop-in. Port code and
# authorization use the installed binaries. Only the Android mount setup differs.
set -eu
prefix=/usr/libexec/marble-camera-capture-v3
if [ ! -d "$prefix" ]; then prefix=/usr/libexec/marble-camera-viewfinder-v2; fi
install -m 0500 "$prefix/camera/camera-frame-probe" /fixture-android/probe
exec env ANDROID_I18N_ROOT=/system LD_LIBRARY_PATH=/vendor/lib64:/system/lib64/bootstrap MARBLE_CAMERA_DAEMON=1 \
    chroot /fixture-android /system/bin/bootstrap/linker64 /probe
