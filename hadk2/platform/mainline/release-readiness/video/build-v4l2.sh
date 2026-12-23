#!/bin/bash
# Scoped codec trial only. Build the same 1.28.6 V4L2 sources with discovery.
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
s=${1:?SFOS sysroot}
echo 'b0c620a4b18b6ee931b4c43bbf1760d308666dc37f730a7e7f1ad327e59ce2df  gst-plugins-good-1.28.6.tar.xz' | sha256sum -c -
grep -q '^Version: 1.28.6$' "$s/usr/lib64/pkgconfig/gstreamer-1.0.pc"
top=$PWD
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
tar -C "$d" -xf gst-plugins-good-1.28.6.tar.xz gst-plugins-good-1.28.6/sys/v4l2 gst-plugins-good-1.28.6/gst-libs/gst/glib-compat-private.h
cd "$d/gst-plugins-good-1.28.6/sys/v4l2"
python3 "$top/enable-probe.py"
cat > config.h <<'END'
#define PACKAGE "gst-plugins-good"
#define PACKAGE_NAME "gst-plugins-good"
#define GETTEXT_PACKAGE "gst-plugins-good-1.0"
#define VERSION "1.28.6"
#define GST_PACKAGE_NAME "GStreamer Good Plug-ins - Marble isolated V4L2 trial"
#define GST_PACKAGE_ORIGIN "https://gstreamer.freedesktop.org/"
#define GST_LICENSE "LGPL"
#define GST_V4L2_ENABLE_PROBE 1
#define HAVE_GUDEV 1
#define HAVE_GST_V4L2 1
#define _GNU_SOURCE 1
END
export s
awk '/^v4l2_sources =/{a=1;next} /^]/{a=0} a{print}' meson.build|tr -d "', " > sources
[ "$(wc -l < sources)" -ge 30 ]
xargs -a sources -P1 -n1 bash -c '
 sleep 1
gcc --sysroot="$s" -DHAVE_CONFIG_H -fvisibility=hidden -fstack-protector-strong -O2 -fPIC -Wall -Werror=implicit-function-declaration -I. -I../../gst-libs -I"$s/usr/include/gstreamer-1.0" -I"$s/usr/include/glib-2.0" -I"$s/usr/lib64/glib-2.0/include" -I/usr/include/gudev-1.0 -c "$1"
' --
gcc --sysroot="$s" -shared -Wl,-z,relro,-z,now,-z,defs -o "$top/libgstvideo4linux2.so" ./*.o -L"$s/usr/lib64" -Wl,-rpath-link,"$s/usr/lib64" -Wl,-rpath-link,"$s/lib64" -lgstallocators-1.0 -lgstvideo-1.0 -lgstbase-1.0 -lgstreamer-1.0 -lgobject-2.0 -lglib-2.0 -l:libgudev-1.0.so.0
cd "$top"
sha256sum gst-check fixture.h264-framed libgstvideo4linux2.so >gst.sha256
readelf -d libgstvideo4linux2.so|grep NEEDED
nm -D libgstvideo4linux2.so |grep ' T gst_plugin_video4linux2_'
