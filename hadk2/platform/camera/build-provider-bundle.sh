#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
sources=$(realpath "${1:?directory containing libgbinder and libglibutil source checkouts required}")
output=$(realpath -m "${2:?new bundle output directory required}")
[[ $(uname -m) == aarch64 ]]

build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
bundle=$build/bundle
mkdir -p "$bundle/bin" "$bundle/lib"
while read -r project revision; do
    mkdir "$build/$project"
    git -C "$sources/$project" archive "$revision" | tar -x -C "$build/$project"
done <<'SOURCES'
libgbinder 75bb35c210f705a8ecd767f341d6dfae5ed529b9
libglibutil 200226596c201bb9e8a768284137c3ed33e2303f
SOURCES

cat "$platform/../bluetooth/libgbinder-hidl-context.c.inc" >> "$build/libgbinder/src/gbinder_driver.c"
make -C "$build/libgbinder" -j4 LIBGLIBUTIL_PATH="$build/libglibutil" KEEP_SYMBOLS=1 release
read -r -a glib_cflags <<< "$(pkg-config --cflags glib-2.0 gobject-2.0)"
read -r -a glib_libs <<< "$(pkg-config --libs glib-2.0 gobject-2.0)"
binder_cflags=(-I"$build/libglibutil/include" -I"$build/libgbinder/include" -I"$build/libgbinder/src")
binder_libs=("$build/libgbinder/build/release/libgbinder.a" "$build/libglibutil/build/release/libglibutil.a")

for name in probe-camera-hidl-services marble-camera-aidl-registry probe-camera-provider; do
    cc -O2 -Wall -Wextra -Werror "${binder_cflags[@]}" "${glib_cflags[@]}" "$platform/$name.c" \
        "${binder_libs[@]}" "${glib_libs[@]}" -o "$bundle/bin/$name"
    ldd "$bundle/bin/$name"
done > "$build/dependencies"
if grep -Fq 'not found' "$build/dependencies"; then
    cat "$build/dependencies" >&2
    exit 1
fi
awk '$2 == "=>" && $3 ~ /^\// { print $3 } $1 ~ /^\/[^ ]*ld-linux/ { print $1 }' "$build/dependencies" |
    sort -u | while IFS= read -r library; do install -m 0755 "$library" "$bundle/lib/"; done
test -x "$bundle/lib/ld-linux-aarch64.so.1"

cc -O2 -Wall -Wextra -Werror -static "$platform/camera-property-service.c" -o "$bundle/bin/camera-property-service"
cc -O2 -Wall -Wextra -Werror -static "$platform/../bluetooth/create-hwbinder.c" -o "$bundle/bin/create-hwbinder"
install -m 0755 "$platform/probe-native-camera-provider.sh" "$bundle/"
(cd "$bundle" && sha256sum bin/* lib/* probe-native-camera-provider.sh > SHA256SUMS)
mkdir "$output"
tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 -C "$bundle" -czf "$output/marble-native-camera-provider.tar.gz" .
(cd "$output" && sha256sum marble-native-camera-provider.tar.gz > SHA256SUMS)
