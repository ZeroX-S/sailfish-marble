#!/usr/bin/env bash
set -euo pipefail

# Run in the ARM64 Lima build VM. The pinned archive and headers are read-only.
[[ $(uname -m) == aarch64 ]]
workspace=${1:?pass the staged workspace directory}
archive=${2:?pass archive native-audio/registry/durable-upstream.tar.gz}
headers=${3:?pass the BlueZ header include directory}
output=${4:?pass an empty output directory}
bridge=$workspace/device/hal-bridge
proven=$workspace/device/peripherals/bluetooth
mkdir -p "$output/payload/usr/libexec/marble-hal" "$output/payload/etc/systemd/system"
bindir=$output/payload/usr/libexec/marble-hal
build=$(mktemp -d /tmp/marble-sol-hal/build.XXXXXX)
trap 'rm -rf "$build"' EXIT
printf 'de3f407183df7ba49711b1cf166e85c7388d044fd0c81e7db1cac204ec9893cd  %s\n' "$archive" | sha256sum -c
tar --warning=no-unknown-keyword -xf "$archive" -C "$build" --exclude='*/.git'
cat "$proven/libgbinder-hidl-context.c.inc" >> "$build/libgbinder/src/gbinder_driver.c"
patch --batch --forward -d "$build/bluebinder" -p1 < "$proven/bluebinder-hidl-device.patch"
patch --batch --forward -d "$build/bluebinder" -p1 < "$bridge/bluebinder-compiler.patch"
make -C "$build/libgbinder" -j4 LIBGLIBUTIL_PATH="$build/libglibutil" KEEP_SYMBOLS=1 release

read -r -a glib_flags <<< "$(pkg-config --cflags glib-2.0 gobject-2.0)"
read -r -a glib_libs <<< "$(pkg-config --static --libs glib-2.0 gobject-2.0)"
binder_flags=(-I"$headers" -I"$build/libglibutil/include" -I"$build/libgbinder/include" -I"$build/libgbinder/src")
binder_libs=("$build/libgbinder/build/release/libgbinder.a" "$build/libglibutil/build/release/libglibutil.a")
warnings=(-O2 -Wall -Wextra -Werror)
cc "${warnings[@]}" -static -I"$headers" "$bridge/hal-helper.c" -o "$bindir/hal-helper"
# Notify systemd after the proven registry has claimed Binder context zero.
sed '/^int marble_claim_hidl_context/a int marble_notify_ready(void);' "$proven/marble-bt-registry.c" |
    sed '/g_print("marble_hwbinder_registry=ready/i\            if (marble_notify_ready() < 0) { perror("systemd readiness"); return 1; }' \
        > "$build/registry.c"
cc "${warnings[@]}" "${binder_flags[@]}" "${glib_flags[@]}" -Dmain=marble_registry_main \
    -c "$build/registry.c" -o "$build/registry.o"
cc "${warnings[@]}" -static "${binder_flags[@]}" "${glib_flags[@]}" "$build/registry.o" \
    "$bridge/binder-client.c" "$bridge/notify.c" "${binder_libs[@]}" "${glib_libs[@]}" \
    -o "$bindir/hwservicemanager"
cc "${warnings[@]}" -static -DUSE_SYSTEMD=0 "${binder_flags[@]}" "${glib_flags[@]}" \
    "$build/bluebinder/bluebinder.c" "${binder_libs[@]}" "${glib_libs[@]}" -o "$bindir/bluebinder"
strip "$bindir"/{hal-helper,hwservicemanager,bluebinder}

python3 "$proven/build-hal-properties.py" "$bindir/hal.properties"
install -m 0755 "$bridge"/{marble-hal-mounts,seed-sensors,binder-fs,ready,run-vendor} "$bindir/"
units=$workspace/systemd/marble-hal
unit_output=$output/payload/etc/systemd/system
install -m 0644 "$units"/*.service "$units"/*.target "$unit_output/"
for unit in bluetooth sensorfwd; do
    install -d "$unit_output/$unit.service.d"
    install -m 0644 "$units/$unit.service.d/96-marble-hal.conf" "$unit_output/$unit.service.d/"
done
install -m 0755 "$bridge/install-hal-bt-sensors.sh" "$output/"
(
    cd "$output"
    find payload -type f | LC_ALL=C sort | xargs sha256sum
    sha256sum install-hal-bt-sensors.sh
) > "$output/SHA256SUMS"
