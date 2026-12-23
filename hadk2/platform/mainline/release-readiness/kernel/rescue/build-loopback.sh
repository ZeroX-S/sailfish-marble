#!/bin/bash
# Compile only the test UDC. It is never included in handset payloads.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH
export LOCALVERSION=-marble-hadk2 KBUILD_BUILD_VERSION=8-postmarketOS
export KBUILD_BUILD_USER=marble KBUILD_BUILD_HOST=marble-hadk KBUILD_BUILD_TIMESTAMP='Mon Dec  1 00:00:00 UTC 2026'
test "$(uname -m)" = aarch64
source=$PWD/linux
out=$PWD/power-abi/obj
dest=$PWD/rescue-virt
[ "$(cat "$out/include/config/kernel.release")" = 7.2.8-marble-hadk2 ]
sha256sum --quiet -c - <<'SUM'
2022a74e699959307f40e5ad62c26c8e2d8354b7367f7acfefa8fc21790b25a3  linux/drivers/usb/gadget/udc/dummy_hcd.c
727ab055fc12f3668b6991fe065376f4539ed6c4768a9a04505c290b1b46db19  power-abi/obj/Module.symvers
SUM
[ ! -e "$dest" ]
mkdir -m700 "$dest"
cd "$dest"
mkdir build modules
cp "$source/drivers/usb/gadget/udc/dummy_hcd.c" build/
echo 'obj-m := dummy_hcd.o' > build/Makefile
make -C "$source" O="$out" M="$dest/build" ARCH=arm64 LLVM=1 modules
llvm-strip -g -o modules/dummy_hcd.ko build/dummy_hcd.ko
tree=$dest/../power-abi/release-tree/lib/modules/7.2.8-marble-hadk2/kernel/drivers
cp "$tree"/net/usb/{usbnet,cdc_ether}.ko "$tree"/usb/class/cdc-acm.ko modules/
for file in modules/*.ko;do
 modinfo -F vermagic "$file" |grep -F '7.2.8-marble-hadk2 '
 modinfo -F depends "$file"
done
sha256sum modules/*.ko |tee modules.sha256
