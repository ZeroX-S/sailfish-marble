#!/bin/sh
# Build with the pinned Wave 3A libgbinder and libglibutil source archive in Lima.
set -eu
source=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
upstream=${1:?pass extracted libgbinder/libglibutil source directory}
output=${2:?pass output binary directory}
upstream=$(CDPATH='' cd -P "$upstream" && pwd)
[ "$(uname -m)" = aarch64 ]
binder=$upstream/libgbinder
util=$upstream/libglibutil
mkdir -p "$output"
make -C "$binder" LIBGLIBUTIL_PATH="$util" KEEP_SYMBOLS=1 release
# pkg-config emits space-delimited compiler and linker arguments.
cc -O2 -Wall -Wextra -Werror -static $(pkg-config --cflags glib-2.0 gobject-2.0) \
    -I"$binder/include" -I"$binder/src" -I"$util/include" "$source/binder-registry.c" \
    "$binder/build/release/libgbinder.a" "$util/build/release/libglibutil.a" \
    $(pkg-config --static --libs glib-2.0 gobject-2.0) -o "$output/hwservicemanager"
cp "$output/hwservicemanager" "$output/servicemanager"
cc -O2 -Wall -Wextra -Werror -static "$source/enter-android.c" -o "$output/enter-android"
cc -O2 -Wall -Wextra -Werror -static "$source/radio-property-service.c" -o "$output/radio-properties"
strip "$output/hwservicemanager" "$output/servicemanager" "$output/enter-android" "$output/radio-properties"
