#!/bin/bash
# Build native Sailfish control and the static Android-namespace entry helper.
set -euo pipefail
export LC_ALL=C
if [[ $# != 5 || $(uname -s):$(uname -m) != Linux:aarch64 ]]; then
    printf 'Usage (aarch64 Linux): %s GBINDER_INCLUDE GLIBUTIL_INCLUDE GBINDER_LIBDIR TARGET_LIBDIR NEW_OUTPUT\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
headers=$(realpath -- "$1")
gutil=$(realpath -- "$2")
binder=$(realpath -- "$3")
target=$(realpath -- "$4")
parent=$(realpath -- "$(dirname -- "$5")")
output=$parent/$(basename -- "$5")
[[ ! -e $output && ! -L $output && -f $headers/gbinder.h && -f $gutil/gutil_types.h ]]
[[ -f $binder/libgbinder.so.1 && -f $target/libglibutil.so.1 ]]
for file in "$binder/libgbinder.so.1" "$target/libglibutil.so.1"; do
    readelf -h "$file" | grep -Fq 'Machine:                           AArch64'
done
read -ra gio_cflags <<< "$(pkg-config --cflags gio-2.0)"
read -ra gio_libs <<< "$(pkg-config --libs gio-2.0)"
mkdir "$output"
cc=${CC:-gcc}
"$cc" -O2 -Wall -Wextra -Werror -I"$headers" -I"$gutil" "${gio_cflags[@]}" \
    "$source/wifi-connman-controller.c" "$source/wifi-hidl-client.c" \
    -L"$binder" -Wl,-rpath-link,"$target" -l:libgbinder.so.1 "${gio_libs[@]}" \
    -o "$output/wifi-connman-controller"
"$cc" -O2 -Wall -Wextra -Werror -static "$source/run-android-wifi.c" -o "$output/run-android-wifi"
"$cc" -O2 -Wall -Wextra -Werror -static "$source/v9-wifi-profile.c" \
    -lcrypto -ldl -pthread -o "$output/v9-wifi-profile"
for binary in run-android-wifi v9-wifi-profile; do
    if readelf -l "$output/$binary" | grep -q INTERP; then exit 1; fi
done
readelf -d "$output/wifi-connman-controller" | grep -Fq 'libgbinder.so.1'
(
    cd "$output"
    sha256sum run-android-wifi v9-wifi-profile wifi-connman-controller > SHA256SUMS
    "$cc" --version | head -n 1 > COMPILER
)
printf 'marble_wifi_native_tools=ready|arch=aarch64|output=%s\n' "$output"
