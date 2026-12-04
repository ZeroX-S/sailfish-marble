#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
modules=$(realpath "${1:?matched kernel module directory required}")
symvers=$(realpath "${2:?matched kernel symbol table required}")
ngfd=$(realpath "${3:?Sailfish ngfd 1.4.13 checkout required}")
output=$(realpath -m "${4:?new haptics bundle output directory required}")

[[ $(uname -m) == aarch64 ]]
[[ $(git -C "$ngfd" rev-parse HEAD) == 3372625b3a221fdbdcc3dbb225e93df34ac307c0 ]]
mkdir "$output"
mkdir "$output/bin" "$output/lib" "$output/modules"
python3 "$platform/../../kernel/stage-native-modules.py" "$modules" "$output/modules" \
    nvmem_qcom-spmi-sdam.ko qcom-hv-haptics.ko > "$output/modules.load"
python3 "$platform/../../kernel/check-kernel-module-crcs.py" "$symvers" "$output/modules" --require-all
printf '%s\n' "${modules##*/}" > "$output/kernel.release"

build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
git -C "$ngfd" archive HEAD | tar -x -C "$build"
patch --batch --forward -d "$build" -p1 < "$platform/ngfd-configured-haptics-device.patch"
read -ra glib_flags <<< "$(pkg-config --cflags glib-2.0)"
read -ra glib_libs <<< "$(pkg-config --libs glib-2.0)"
read -ra gio_flags <<< "$(pkg-config --cflags gio-2.0)"
read -ra gio_libs <<< "$(pkg-config --libs gio-2.0)"
ffm="$build/src/plugins/ffmemless"
cc -O2 -fPIC -shared -s -I"$build/src/include" "${glib_flags[@]}" \
    "$ffm/plugin.c" "$ffm/ffmemless.c" -o "$output/lib/libngfd_ffmemless.so" "${glib_libs[@]}"
cc -O2 -Wall -Wextra -Werror -static -s "$platform/probe-native-haptics.c" \
    -o "$output/bin/probe-native-haptics"
cc -O2 -Wall -Wextra -Werror -s "${gio_flags[@]}" "$platform/probe-ngfd-haptics.c" \
    -o "$output/bin/probe-ngfd-haptics" "${gio_libs[@]}"
install -m 0644 "$build/COPYING" "$output/ngfd.LICENSE"
(
    cd "$output"
    sha256sum kernel.release modules.load modules/*.ko bin/* lib/* ngfd.LICENSE > SHA256SUMS
)
