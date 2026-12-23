#!/bin/bash
set -euo pipefail
s=${1:?5.3.0.26 GStreamer sysroot}
grep -q '^Version: 1.28.6$' "$s/usr/lib64/pkgconfig/gstreamer-1.0.pc"
l=$s/usr/lib64
gcc --sysroot="$s" -Werror -Wall -Wextra -O2 -fstack-protector-strong -Wl,-z,relro,-z,now -I"$s/usr/include/gstreamer-1.0" -I"$s/usr/include/glib-2.0" -I"$l/glib-2.0/include" -o gst-check gst-check.c -L"$l" -Wl,-rpath-link,"$l" -Wl,-rpath-link,"$s/lib64" -lgstapp-1.0 -lgstvideo-1.0 -lgstreamer-1.0 -lgobject-2.0 -lglib-2.0
sha256sum gst-check fixture.h264-framed >gst.sha256
readelf -d gst-check |grep NEEDED
