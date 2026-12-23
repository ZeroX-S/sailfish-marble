#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
stock=$(realpath "${1:?supply the verified stock LineageOS boot.img}")
mkbootimg=$(realpath "${2:?supply the path to mkbootimg.py}")
runtime=$(realpath "${3:?supply the Sailfish smoke rootfs directory}")
build=$(realpath -m "${4:?supply a new build directory}")
id=${5:?supply a unique 16 hexadecimal character run ID}
[[ $id =~ ^[0-9a-f]{16}$ ]]
[[ $(uname -m) == aarch64 ]]
printf '%s  %s\n' 6e723ec7f6ac71468d1e1de91e472e18cc8e2cd6699929b3b5e8f7c7163f06a2 "$stock" | sha256sum -c
test -x "$runtime/bin/sh"
grep -Fx 'ID=sailfishos' "$runtime/etc/sailfish-release"
grep -Fx 'VERSION_ID=5.1.0.11' "$runtime/etc/sailfish-release"
mkdir "$build" "$build/rootfs"
python3 "$(dirname "$mkbootimg")/unpack_bootimg.py" --boot_img "$stock" --out "$build/unpacked"
cd "$build/rootfs"
lz4 -dc "$build/unpacked/ramdisk" | cpio -idm --quiet
mv init init.android
cp -a "$runtime" marble-sailfish
cc -O2 -Wall -Wextra -Werror -static -s "-DWITNESS_ID=\"$id\"" "$platform/stock-init-witness.c" -o init
file init init.android
find . -print0 | LC_ALL=C sort -z | cpio --null -o -H newc --owner 0:0 --quiet | gzip -9 > "$build/stock-witness.cpio.gz"
bash "$platform/pack-stock-gki-ramdisk.sh" "$stock" "$mkbootimg" "$build/stock-witness.cpio.gz" "$build/packed"
cat "$build/packed/SHA256SUMS"
