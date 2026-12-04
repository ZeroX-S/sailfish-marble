#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
android=$(realpath "${1:?LineageOS source tree required}")
graph=$(realpath "${2:?AudioReach Graph Services build output required}")/prefix
agm=$(realpath "${3:?AudioReach AGM build output required}")
output=$(realpath -m "${4:?new PAL build output directory required}")
cc=${CC:-cc}
cxx=${CXX:-c++}
tinyalsa="$agm/prefix-tinyalsa"
pal="$android/hardware/qcom-caf/sm8450/audio/pal"
media="$android/system/media"
tinycompress="$android/external/tinycompress"
cutils="$android/system/core/libcutils"
source="$output/source"
compat="$output/compat"
lib="$output/prefix/lib"

[[ $(uname -m) == aarch64 ]]
mkdir "$output"
mkdir -p "$source/audio/include" "$compat/include/cutils" "$lib"
cp -a "$pal" "$source/pal"
cp -a "$media/audio/include/system" "$source/audio/include/"
patch --batch --forward -d "$source" -p1 < "$platform/audioreach-pal-linux.patch"
cp -a "$platform/pal-compat/"{cutils,log} "$compat/include/"
cp -a "$cutils/include/cutils/"{str_parms.h,hashmap.h,memory.h} "$compat/include/cutils/"

"$cc" -O2 -Wall -Wextra -Werror -fPIC -I"$compat/include" -c \
    "$platform/pal-compat/properties.c" -o "$compat/properties.o"
"$cxx" -O2 -fPIC -shared -Wl,-soname,libmarble-pal-compat.so -Wl,--no-undefined \
    -I"$compat/include" "$cutils/"{hashmap.cpp,str_parms.cpp} "$compat/properties.o" \
    -pthread -o "$lib/libmarble-pal-compat.so"

route="$media/audio_route"
"$cc" -O2 -fPIC -shared -Wl,-soname,libaudioroute.so -Wl,--no-undefined \
    -I"$compat/include" -I"$tinyalsa/include" -I"$route/include" "$route/audio_route.c" \
    -L"$tinyalsa/lib" -Wl,-rpath-link,"$tinyalsa/lib" -ltinyalsa -lexpat -o "$lib/libaudioroute.so"
"$cc" -O2 -fPIC -shared '-D__unused=__attribute__((unused))' \
    -Wl,-soname,libtinycompress.so -Wl,--no-undefined -I"$tinycompress/include" \
    "$tinycompress/"{compress.c,compress_hw.c,compress_plugin.c,snd_utils.c,utils.c} \
    -ldl -o "$lib/libtinycompress.so"

cd "$source/pal"
autoreconf -vif
export CPPFLAGS="-I$compat/include -I$route/include -I$tinycompress/include -I$source/audio/include \
-I$graph/include -I$graph/include/spf -I$graph/include/spf/asps \
-I$agm/prefix/include -I$tinyalsa/include"
export LDFLAGS="-L$lib -L$graph/lib -L$agm/prefix/lib -L$tinyalsa/lib \
-Wl,-rpath-link,$lib -Wl,-rpath-link,$graph/lib -Wl,-rpath-link,$agm/prefix/lib \
-Wl,-rpath-link,$tinyalsa/lib -Wl,--no-undefined"
./configure --prefix="$output/prefix" --without-glib --with-spf="$graph/include/spf" \
    --without-acdbdata --with-compress
make -j "${MARBLE_BUILD_JOBS:-3}" libpal.la
strip --strip-unneeded -o "$lib/libpal.so" .libs/libpal.so
patchelf --remove-rpath "$lib/libpal.so"

"$cc" -std=gnu11 -Wall -Wextra -Werror -O2 -isystem "$source/pal" -L"$lib" \
    -Wl,-rpath-link,"$lib" -Wl,-rpath-link,"$graph/lib" -Wl,-rpath-link,"$agm/prefix/lib" \
    -Wl,-rpath-link,"$tinyalsa/lib" "$platform/probe-audioreach-pal.c" -lpal \
    -o "$output/probe-audioreach-pal"
