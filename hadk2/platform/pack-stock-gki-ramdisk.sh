#!/usr/bin/env bash
set -euo pipefail

stock=$(realpath "$1")
mkbootimg=$(realpath "$2")
archive=$(realpath "$3")
output=$(realpath -m "$4")
kernel=${5:-}
if [[ -n "$kernel" ]]; then kernel=$(realpath "$kernel"); fi
printf '%s  %s\n' 6e723ec7f6ac71468d1e1de91e472e18cc8e2cd6699929b3b5e8f7c7163f06a2 "$stock" | sha256sum -c
mkdir "$output"
python3 "$(dirname "$mkbootimg")/unpack_bootimg.py" --boot_img "$stock" --out "$output/stock"
kernel=${kernel:-$output/stock/kernel}
gzip -dc "$archive" | lz4 -l -12 - "$output/ramdisk.lz4"
python3 "$mkbootimg" --header_version 4 --os_version 15.0.0 --os_patch_level 2025-09 \
    --kernel "$kernel" --ramdisk "$output/ramdisk.lz4" --cmdline 'panic=10' -o "$output/boot.img"
test "$(stat -c %s "$output/boot.img")" -le "$((0x0c000000))"
(
    cd "$output"
    sha256sum boot.img ramdisk.lz4 > SHA256SUMS
    sha256sum -c SHA256SUMS
)
