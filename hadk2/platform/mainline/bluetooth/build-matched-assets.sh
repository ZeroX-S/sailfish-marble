#!/bin/bash
# Build the board power ABI against the exact kernel and collect its BT modules.
set -euo pipefail
export LC_ALL=C
if [[ $# != 4 || $(uname -s):$(uname -m) != Linux:aarch64 ]]; then
    printf 'Usage (aarch64 Linux): %s KERNEL_BUNDLE PREPARED_KERNEL_SOURCE PREPARED_HEADERS NEW_OUTPUT\n' "$0" >&2
    exit 2
fi
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
kernel=$(realpath -- "$1")
source=$(realpath -- "$2")
headers=$(realpath -- "$3")
parent=$(realpath -- "$(dirname -- "$4")")
output=$parent/$(basename -- "$4")
[[ ! -e $output && ! -L $output ]]
(cd "$kernel"; sha256sum -c --quiet --strict SHA256SUMS)
[[ $(cat "$kernel/kernel.release") = 7.2.8 ]]
cmp "$kernel/Module.symvers" "$headers/Module.symvers"
cmp "$kernel/.config" "$headers/.config"
[[ $(cat "$headers/include/config/kernel.release") = 7.2.8 ]]
work=$(mktemp -d "$parent/.marble-bt-assets.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/module" "$work/assets"
cp -- "$here/marble-btpower.c" "$work/module/"
printf '%s\n' 'obj-m += marble-btpower.o' > "$work/module/Makefile"
make -C "$source" O="$headers" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS \
    M="$work/module" modules
install -m 0644 "$work/module/marble-btpower.ko" "$work/assets/"
for name in ecc ecdh_generic bluetooth rfcomm bnep hci_vhci; do
    module=$(modinfo -b "$kernel" -k 7.2.8 -n "$name")
    [[ $module == "$kernel/lib/modules/7.2.8/"* && -f $module && ! -L $module ]]
    case "$module" in
        *.ko.zst) zstd -qdc -- "$module" > "$work/assets/$name.ko" ;;
        *.ko) cp -- "$module" "$work/assets/$name.ko" ;;
        *) exit 1 ;;
    esac
done
for module in "$work/assets"/*.ko; do
    [[ $(modinfo -F vermagic "$module") == '7.2.8 '* ]]
done
llvm-nm -u -j "$work/assets"/*.ko | sed '/^$/d; /:$/d' | sort -u > "$work/imports"
llvm-nm --defined-only -j "$work/assets"/*.ko | sed -n 's/^__ksymtab_//p' | sort -u > "$work/bundle-exports"
# Modules in this bundle provide Bluetooth/ECDH symbols to one another.
# Only dependencies outside the bundle must exist before the first insmod.
comm -23 "$work/imports" "$work/bundle-exports" > "$work/assets/kernel-symbols"
awk 'NR==FNR {exports[$2]=1; next} !($1 in exports) {print "Missing kernel export " $1; bad=1} END {exit bad}' \
    "$kernel/Module.symvers" "$work/imports"
cmp "$kernel/Module.symvers" "$headers/Module.symvers"
cmp "$kernel/.config" "$headers/.config"
{
    printf 'format=marble-bluetooth-matched-assets-v1\n'
    printf 'kernel_image_sha256=%s\n' "$(sha256sum "$kernel/Image" | cut -d ' ' -f 1)"
    printf 'kernel_symbols_sha256=%s\n' "$(sha256sum "$kernel/Module.symvers" | cut -d ' ' -f 1)"
    printf 'power_source_sha256=%s\n' "$(sha256sum "$here/marble-btpower.c" | cut -d ' ' -f 1)"
} > "$work/assets/SOURCE"
(cd "$work/assets"; sha256sum *.ko kernel-symbols SOURCE > SHA256SUMS)
mv -T -- "$work/assets" "$output"
printf 'marble_bluetooth_assets=ready|kernel=7.2.8|source=matched-full-kernel|output=%s\n' "$output"
