#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
source=$(realpath "${1:?libssc source checkout required}")
fastrpc=$(realpath "${2:?verified matched FastRPC module archive required}")
mapper=$(realpath "${3:?verified PD mapper archive required}")
qrtr=$(realpath "${4:?matched qrtr-smd.ko required}")
symvers=$(realpath "${5:?paired kernel symbol table required}")
output=$(realpath -m "${6:?new SSC bundle output directory required}")

[[ $(uname -m) == aarch64 ]]
printf '%s  %s\n' \
    ddfb68b7a9c4f14fefbc726cbd3e0a7d4759f3f7a41fa6b58f5eb61cb06b7872 "$fastrpc" \
    1f864f5af7fbe0a37017199aa278617d0bcbdb9e8839c0964144b2e3158aa1e5 "$mapper" \
    dd98dd08e1ecbf8d0e77f33c5ee38d5cb162e65244c62398f7bac66945a3682a "$qrtr" | sha256sum -c

build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
bundle=$build/bundle
mkdir -p "$build/source" "$bundle/kernel" "$bundle/mapper" "$bundle/lib"
git -C "$source" archive 256552587dfb0653a7cddec6145826533d42b26e | tar -x -C "$build/source"
meson setup "$build/build" "$build/source" --prefix "$build/installed" --libdir lib
meson compile -C "$build/build" ssccli
install -m 0755 "$build/build/src/ssccli" "$bundle/ssccli"
read -r -a gio_cflags <<< "$(pkg-config --cflags gio-2.0)"
read -r -a gio_libs <<< "$(pkg-config --libs gio-2.0)"
cc -O2 -Wall -Wextra -Werror "${gio_cflags[@]}" -I"$build/source/src" \
    "$platform/ssc-accelerometer-uinput.c" -L"$build/build/src" -lssc "${gio_libs[@]}" -lm \
    -o "$bundle/ssc-accelerometer-uinput"
cc -O2 -Wall -Wextra -Werror "${gio_cflags[@]}" "$platform/probe-sensorfw-bus.c" "${gio_libs[@]}" \
    -o "$bundle/probe-sensorfw-bus"
LD_LIBRARY_PATH="$build/build/src${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    ldd "$build/build/src/ssccli" "$bundle/ssc-accelerometer-uinput" "$bundle/probe-sensorfw-bus" > "$build/dependencies"
if grep -Fq 'not found' "$build/dependencies"; then cat "$build/dependencies" >&2; exit 1; fi
awk '$2 == "=>" && $3 ~ /^\// { print $3 } $1 ~ /^\/[^ ]*ld-linux/ { print $1 }' "$build/dependencies" |
    sort -u | while IFS= read -r library; do install -m 0755 "$library" "$bundle/lib/"; done

tar -xzf "$fastrpc" -C "$bundle/kernel"
(cd "$bundle/kernel" && sha256sum -c SHA256SUMS)
install -m 0644 "$qrtr" "$bundle/kernel/modules/qrtr-smd.ko"
printf '%s\n' qrtr-smd.ko >> "$bundle/kernel/modules.load"
python3 "$platform/../check-kernel-module-crcs.py" "$symvers" "$bundle/kernel/modules" --require-all
modinfo -F vermagic "$qrtr" | cut -d' ' -f1 > "$bundle/kernel.release"
tar -xzf "$mapper" -C "$bundle/mapper"
install -m 0755 "$platform/probe-native-ssc.sh" "$platform/probe-sensorfw-orientation.sh" "$bundle/"
if [[ -n ${MARBLE_SENSORFW_PLUGINS_DIR:-} ]]; then
    plugins=$(realpath "$MARBLE_SENSORFW_PLUGINS_DIR")
    (cd "$plugins" && sha256sum -c SHA256SUMS)
    mkdir "$bundle/sensorfw"
    install -m 0755 "$plugins/"{libalssensor-qt5.so,libproximitysensor-qt5.so,libproximityadaptor-evdev-qt5.so,libaccelerometeradaptor-qt5.so,libgyroadaptor-evdev-qt5.so,libmagnetometeradaptor-evdev-qt5.so} \
        "$bundle/sensorfw/"
fi
(
    cd "$bundle"
    sha256sum ssccli ssc-accelerometer-uinput probe-sensorfw-bus lib/* kernel/modules.load kernel/modules/*.ko mapper/bin/* \
        mapper/lib/* kernel.release probe-native-ssc.sh probe-sensorfw-orientation.sh > SHA256SUMS
    if [[ -d sensorfw ]]; then sha256sum sensorfw/* >> SHA256SUMS; fi
)
mkdir "$output"
tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 -C "$bundle" -czf "$output/marble-native-ssc.tar.gz" .
(cd "$output" && sha256sum marble-native-ssc.tar.gz > SHA256SUMS)
