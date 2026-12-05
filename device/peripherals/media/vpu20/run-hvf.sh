#!/bin/sh
# Run on the Apple host. Only emulated QEMU virt hardware is attached.
set -eu
[ "$#" -eq 2 ] || { echo "usage: $0 VM_BUILD_DIR FRESH_HOST_SCRATCH" >&2; exit 2; }
vm=$1
scratch=$2
mkdir "$scratch"
case "$vm" in /var/lib/marble-hadk/build-vpu20-diag-v1/run-*) ;; *) exit 2 ;; esac
camera=/var/lib/marble-hadk/build-camera-suspend
src=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
. "$src/../../camera/run-timeout.sh"
export TMPDIR="$scratch"
limactl copy "marble-hadk:$vm/hvf.img" "$scratch/lifecycle.img"
cp "$scratch/lifecycle.img" "$scratch/faults.img"
limactl copy "marble-hadk:$camera/kernel-output/arch/arm64/boot/Image" "$scratch/Image"
qemu-system-aarch64 -machine "virt,accel=hvf,dumpdtb=$scratch/virt.dtb" -cpu host -smp 3 -m 2048 \
    -nodefaults -display none -nic none -device qemu-xhci,id=xhci \
    -drive file="$scratch/faults.img",if=none,format=raw,id=vol \
    -device usb-storage,bus=xhci.0,drive=vol > "$scratch/dump-dtb.log" 2>&1
limactl shell marble-hadk -- sudo tee "$vm/virt.dtb" < "$scratch/virt.dtb" > /dev/null
limactl shell marble-hadk -- sudo fdtoverlay -i "$vm/virt.dtb" -o "$vm/faults.dtb" "$vm/vpu20-faults.dtbo"
limactl copy "marble-hadk:$vm/faults.dtb" "$scratch/faults.dtb"
boot() {
    name=$1
    append=$2
    shift 2
    run_timeout 50 qemu-system-aarch64 -machine virt,accel=hvf -cpu host -smp 3 -m 2048 \
        -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
        -device qemu-xhci,id=xhci -drive file="$scratch/$name.img",if=none,format=raw,id=vol,cache=directsync \
        -device usb-storage,bus=xhci.0,drive=vol -kernel "$scratch/Image" \
        -append "console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/init loglevel=4 $append" \
        "$@" > "$scratch/$name.serial" 2>&1
}
boot lifecycle '' &
lifecycle=$!
boot faults vpu20_faults -dtb "$scratch/faults.dtb" &
faults=$!
status=0
wait "$lifecycle" || status=1
wait "$faults" || status=1
grep -q '^VPU20_HVF_LIFECYCLE_PASS' "$scratch/lifecycle.serial" || status=1
grep -q '^VPU20_HVF_CLOCK_FAULTS_PASS' "$scratch/faults.serial" || status=1
for log in "$scratch/lifecycle.serial" "$scratch/faults.serial"; do
    grep -q 'reboot: Power down' "$log" || status=1
    if grep -Ei 'Kernel panic|Oops:|BUG:|WARNING: CPU|Unable to handle kernel|SError Interrupt|slab-out-of-bounds|use-after-free|refcount_t:' "$log"; then
        status=1
    fi
done
exit "$status"
