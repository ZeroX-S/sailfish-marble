#!/bin/bash
set -euo pipefail
r=${MARBLE_RELEASE:-/var/lib/marble-hadk/halium-api32/release-5.3.0.26/official-userland/resolver-root}
loader=$r/lib/ld-linux-aarch64.so.1
release_libs=$r/lib64:$r/usr/lib64:$r/usr/lib64/pulseaudio
grep -Fx 'VERSION_ID=5.3.0.26' "$r/etc/sailfish-release"
file libgstmarblevideobackend.so
readelf -h libgstmarblevideobackend.so | grep -E 'Class:|Machine:|Type:'
nm -D --defined-only libgstmarblevideobackend.so | grep -E 'qt_plugin_(instance|query_metadata)$'
printf '\n%s\n' 'Sailfish release loader, ldd -r equivalent'
stock=$r/usr/lib64/qt5/plugins/video/declarativevideobackend/libgstnemovideotexturebackend.so
sha256sum "$stock"
for lib in "$PWD/libgstmarblevideobackend.so" "$stock"; do
    printf '\n%s\n' "$lib"
    LD_LIBRARY_PATH="$release_libs" LD_TRACE_LOADED_OBJECTS=1 LD_BIND_NOW=1 LD_WARN=1 \
        "$loader" --inhibit-cache "$lib" > deps.txt
    cat deps.txt
    if grep -E 'not found|undefined symbol' deps.txt; then exit 1; fi
    awk -v root="$r/" '/ => / && index($3,root)!=1 { bad=1 } END { exit bad }' deps.txt
done
export GST_PLUGIN_SYSTEM_PATH_1_0= GST_PLUGIN_PATH_1_0= GST_REGISTRY="$PWD/gst-registry.bin"
LD_LIBRARY_PATH="$release_libs" "$loader" --inhibit-cache ./check-nv21 "$PWD/libgstmarblevideobackend.so" "$stock"

mkdir -p label-input dconf
cp 91-marble-camera-labels label-input/
printf 'user-db:vendor\n' > dconf-profile
export DCONF_PROFILE="$PWD/dconf-profile" XDG_CONFIG_HOME="$PWD"
LD_LIBRARY_PATH="$release_libs" "$loader" --inhibit-cache "$r/usr/bin/dconf" compile dconf/vendor label-input
labels=$(LD_LIBRARY_PATH="$release_libs" "$loader" --inhibit-cache "$r/usr/bin/dconf" read /apps/jolla-camera/backCameraLabels)
printf 'dconf_back_camera_labels=%s\n' "$labels"
[[ $labels == "['1x', '0.6x']" ]]
