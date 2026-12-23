#!/bin/bash
# Rebuild in a new directory on the ARM64 builder. No hardware or network use.
# Pass the archived build inputs, the preloaded wrap downloads directory,
# the exact native14 RPM and an unused working directory.
set -euo pipefail
here=$(cd -- "$(dirname "$0")" && pwd)
inputs=$(realpath -e "$1");wraps=$(realpath -e "$2");old=$(realpath -e "$3");out=$(realpath -m "$4")
[ ! -e "$out" ]
printf '%s  %s\n' \
 df3f730238e7115e9b38d0db38e79b2168336158ea5dc9bfa2e1ceab561f07ac "$here/contrast-af.h" \
 a12cb93dfa08d9f9d598f06b9efc408cc86a909ff00db634b670254438f2e654 "$inputs/libcamera-base.tar.gz" \
 3e15a562a040220164ab7306fb47b41dc265d4b8b94bb4609662ff733ab703fa "$inputs/android32-sdk-inputs.tar.gz" |sha256sum -c -
(cd "$wraps";sha256sum -c "$here/af15-wraps.sha256")
mkdir "$out";cd "$out"
tar -xf "$inputs/android32-sdk-inputs.tar.gz"
tar -xf "$inputs/libcamera-base.tar.gz"
src=$PWD/libcamera-df8e348d64b4932a0676256ed24f0da3ee9438bc
for file in "$inputs"/camera-patches/*.patch;do patch -d "$src" --batch -p1 < "$file";done
mkdir -p "$src/subprojects/packagecache"
cp "$wraps"/*.zip "$wraps"/*.tar.gz "$src/subprojects/packagecache/"
python3 "$here/apply-libcamera-focus.py" "$src"
bash "$here/setup-android32-sdk.sh" "$PWD"
opts=()
while IFS= read -r opt;do opts+=("-D$opt");done < <(awk -F' = ' '/^b_ndebug = /,/^buildtype = / {print $1 "=" $2}' "$inputs/android-meson-options.ini")
meson setup af-build "$src" --cross-file "$PWD/android32.ini" -Dwrap_mode=nodownload "${opts[@]}"
ninja -C af-build -j4
bash "$here/package-af15.sh" "$old" "$src" "$PWD/af-build" "$PWD/qualified"
