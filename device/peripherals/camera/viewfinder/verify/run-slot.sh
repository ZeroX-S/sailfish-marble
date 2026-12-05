#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-camera-viewfinder
a=../android-source
b=$a/prebuilts/runtime/mainline/runtime/sdk/android/arm64/lib
cc -O2 -fPIE -pie -nostdlib -fno-builtin -fno-stack-protector -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0 \
    -D_Nonnull= -D_Nullable= '-D__INTRODUCED_IN(x)=' '-D__DEPRECATED_IN(x)=' \
    -I"$a/hardware/libhardware/include_all" -I"$a/system/core/libsystem/include" \
    -I"$a/system/core/libcutils/include" -I"$a/frameworks/native/libs/nativewindow/include" \
    -I"$a/frameworks/native/libs/arect/include" "$b/crtbegin_dynamic.o" verify/slot-allocator.c \
    -L"$b" -lc -ldl "$b/crtend_android.o" -Wl,--dynamic-linker,/system/bin/bootstrap/linker64 -o root/slot-allocator
install -m 755 verify/slot-allocator.sh root/slot-allocator.sh
cat > root/slot-init <<'INIT'
#!/bin/sh
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs dev /dev
mount -t tmpfs tmp /run
/bin/sh /slot-allocator.sh
sync
poweroff -f
INIT
chmod 0755 root/slot-init
img=$(mktemp "$PWD/slot.XXXXXX")
trap 'rm -f "$img" "$img.log"' 0
truncate -s 2000M "$img"
mkfs.ext4 -q -F -d root "$img"
ota=/tmp/marble-sol-hal/ota/images
t=../marble-proper-v1/tools
export TMPDIR=$PWD
. ./run-timeout.sh
LD_LIBRARY_PATH=$t/usr/lib/aarch64-linux-gnu
export LD_LIBRARY_PATH
set --
if [ "${QEMU_CAMERA_SYSTEM_HEAP:-0}" = 1 ]; then
    "$t/usr/bin/qemu-system-aarch64" -L "$t/usr/share/qemu" -machine virt,accel=tcg,dumpdtb=virt.dtb \
        -cpu cortex-a57 -smp 3 -m 1500 -nodefaults -display none -nic none
    cp virt.dtb virt-heap.dtb
    fdtput -c virt-heap.dtb /camera-test-heap
    fdtput -t s virt-heap.dtb /camera-test-heap compatible qcom,dma-heaps
    test "$(fdtget virt-heap.dtb /camera-test-heap compatible)" = qcom,dma-heaps
    set -- -dtb "$PWD/virt-heap.dtb"
fi
run_timeout 75 "$t/usr/bin/qemu-system-aarch64" "$@" -L "$t/usr/share/qemu" \
    -machine virt,accel=tcg -cpu cortex-a57 -smp 3 -m 1500 -nodefaults -display none \
    -nic none -monitor none -serial stdio -no-reboot -device qemu-xhci,id=xhci,p2=8,p3=8 \
    -drive file="$img",snapshot=on,if=none,format=raw,id=sf -device usb-storage,bus=xhci.0,drive=sf,port=1 \
    -drive file="$ota/system.img",readonly=on,if=none,format=raw,id=sys -device usb-storage,bus=xhci.0,drive=sys,port=2 \
    -drive file="$ota/system_ext.img",readonly=on,if=none,format=raw,id=ext -device usb-storage,bus=xhci.0,drive=ext,port=3 \
    -drive file="$ota/vendor.img",readonly=on,if=none,format=raw,id=vend -device usb-storage,bus=xhci.0,drive=vend,port=4 \
    -kernel ../marble-core-pidns/arch/arm64/boot/Image \
    -append 'console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/slot-init loglevel=3' > "$img.log" 2>&1
cat "$img.log"
if [ "${QEMU_CAMERA_SYSTEM_HEAP:-0}" = 1 ]; then
    grep -q 'slot_b_gralloc_allocate=0|buffer=1' "$img.log"
    grep -q 'slot_b_gralloc_lock=0|planes=3' "$img.log"
    grep -q 'qemu_slot_alloc_exit=0' "$img.log"
else
    grep -q 'No ion heap of name qcom,system exists' "$img.log"
    grep -q 'slot_b_gralloc_allocate=5|buffer=0' "$img.log"
fi
