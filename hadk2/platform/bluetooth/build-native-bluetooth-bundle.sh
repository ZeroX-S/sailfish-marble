#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
sources=$(realpath "${1:?directory containing the pinned Bluetooth source trees required}")
modules=$(realpath "${2:?directory containing matched btpower.ko, hci_vhci.ko and bnep.ko required}")
symvers=$(realpath "${3:?matched kernel symbol table required}")
release=${4:?matched kernel release required}
output=$(realpath -m "${5:?new bundle output directory required}")

[[ $(uname -m) == aarch64 ]]
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
bundle="$build/bundle"
mkdir -p "$bundle/bin" "$bundle/lib" "$bundle/modules"

while read -r project revision; do
    mkdir "$build/$project"
    git -C "$sources/$project" archive "$revision" | tar -x -C "$build/$project"
done <<'SOURCES'
libgbinder 75bb35c210f705a8ecd767f341d6dfae5ed529b9
libglibutil 200226596c201bb9e8a768284137c3ed33e2303f
bluebinder ebab7c3c3fb15f0eea4db0ff14837066a716f973
SOURCES

cat "$platform/libgbinder-hidl-context.c.inc" >> "$build/libgbinder/src/gbinder_driver.c"
patch --batch --forward -d "$build/bluebinder" -p1 < "$platform/bluebinder-hidl-device.patch"
make -C "$build/libgbinder" -j4 LIBGLIBUTIL_PATH="$build/libglibutil" KEEP_SYMBOLS=1 release

read -r -a glib_cflags <<< "$(pkg-config --cflags glib-2.0 gobject-2.0)"
read -r -a glib_libs <<< "$(pkg-config --libs glib-2.0 gobject-2.0)"
read -r -a gio_cflags <<< "$(pkg-config --cflags gio-2.0)"
read -r -a gio_libs <<< "$(pkg-config --libs gio-2.0)"
binder_cflags=(-I"$build/libglibutil/include" -I"$build/libgbinder/include" -I"$build/libgbinder/src")
binder_libs=("$build/libgbinder/build/release/libgbinder.a" "$build/libglibutil/build/release/libglibutil.a")

for probe in marble-bt-registry probe-marble-hci; do
    cc -O2 -Wall -Wextra -Werror "${binder_cflags[@]}" "${glib_cflags[@]}" "$platform/$probe.c" \
        "${binder_libs[@]}" "${glib_libs[@]}" -o "$bundle/bin/$probe"
done
cc -O2 -Wall -Werror -DUSE_SYSTEMD=0 "${binder_cflags[@]}" "${glib_cflags[@]}" \
    "$build/bluebinder/bluebinder.c" "${binder_libs[@]}" "${glib_libs[@]}" -o "$bundle/bin/bluebinder"
cc -O2 -Wall -Wextra -Werror "${gio_cflags[@]}" "$platform/probe-bluez-discovery.c" \
    "${gio_libs[@]}" -o "$bundle/bin/probe-bluez-discovery"
cc -O2 -Wall -Wextra -Werror -static "$platform/create-hwbinder.c" -o "$bundle/bin/create-hwbinder"

for binary in marble-bt-registry probe-marble-hci bluebinder probe-bluez-discovery; do
    ldd "$bundle/bin/$binary"
done > "$build/dependencies"
if grep -Fq 'not found' "$build/dependencies"; then
    cat "$build/dependencies" >&2
    exit 1
fi
awk '$2 == "=>" && $3 ~ /^\// { print $3 } $1 ~ /^\/[^ ]*ld-linux/ { print $1 }' "$build/dependencies" |
    sort -u | while IFS= read -r library; do install -m 0755 "$library" "$bundle/lib/"; done
test -x "$bundle/lib/ld-linux-aarch64.so.1"

for module in btpower hci_vhci bnep; do
    test "$(modinfo -F vermagic "$modules/$module.ko" | cut -d' ' -f1)" = "$release"
    install -m 0644 "$modules/$module.ko" "$bundle/modules/"
done
python3 "$platform/../check-kernel-module-crcs.py" "$symvers" "$bundle/modules" --require-all
python3 "$platform/build-hal-properties.py" "$bundle/hal.properties"
printf '%s\n' "$release" > "$bundle/kernel.release"
install -m 0755 "$platform/probe-native-bluetooth.sh" "$bundle/"
(
    cd "$bundle"
    sha256sum bin/* lib/* modules/*.ko hal.properties kernel.release probe-native-bluetooth.sh > SHA256SUMS
)
mkdir "$output"
tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 -C "$bundle" -czf "$output/marble-native-bluetooth.tar.gz" .
(cd "$output" && sha256sum marble-native-bluetooth.tar.gz > SHA256SUMS)
