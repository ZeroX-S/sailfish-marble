#!/bin/sh
# Run from the repo root on the Apple HVF host. Only regular fixture images are attached.
set -eu
bundle=work/builds/marble-polish-v1
verify=device/peripherals/polish/verify
evidence=$bundle/evidence
base=/var/lib/marble-hadk
q=$(mktemp -d "$bundle/.hvf.XXXXXX")
work=$base/worker10a/${q##*/}
trap 'rm -rf -- "$q"' 0
mkdir -p "$q/inputs/bundle" "$q/inputs/units"
cp -R "$bundle"/payload "$bundle"/rpms "$q/inputs/bundle/"
for file in install-polish.sh rollback-polish.sh polish-transaction.sh marble-mesa-egl-compat.spec SHA256SUMS README.md; do
    cp "$bundle/$file" "$q/inputs/bundle/"
done
for file in prepare-hvf.sh guest-checks.sh sandbox-check.c; do cp "$verify/$file" "$q/inputs/"; done
for unit in marble-modem-prepare marble-modem-tee marble-mss marble-rmtfs-shadow marble-tftp-shadow marble-radio-state marble-radio-properties marble-radio-hal marble-netd-hal marble-volte-trial; do
    cp "systemd/marble-modem/$unit.service" "$q/inputs/units/"
done
cp systemd/marble-modem/ofono-volte-v1.conf "$q/inputs/units/"
cp device/peripherals/modem/ril_subscription.conf "$q/inputs/"
git show HEAD:device/peripherals/modem/efs-shadow > "$q/inputs/old-efs-shadow"
git show HEAD:device/peripherals/modem/seed-modem-rfs > "$q/inputs/old-seed-modem-rfs"
tar --no-xattrs -cf - -C "$q/inputs" . |
    limactl shell marble-hadk -- sudo sh -eu -c '
        mkdir "$1"
        mkdir "$1/guest-inputs"
        tar -xf - -C "$1/guest-inputs"
        bash "$1/guest-inputs/prepare-hvf.sh" "$1"
        rm -rf -- "$1/root"
    ' sh "$work" > "$evidence/hvf-prepare.log" 2>&1
limactl copy "marble-hadk:$work/root.img" "$q/root.img"
limactl shell marble-hadk -- sudo rm -rf -- "$work"
limactl copy "marble-hadk:$base/marble-core-pidns/arch/arm64/boot/Image" "$q/Image"
. device/peripherals/camera/run-timeout.sh
export TMPDIR
TMPDIR=$(cd "$q" && pwd -P)
boot() {
    log=$1
    seconds=$2
    target=$3
    run_timeout "$seconds" qemu-system-aarch64 -machine virt,accel=hvf -cpu host -smp 3 -m 2048 \
        -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
        -device qemu-xhci,id=xhci -drive file="$q/root.img",if=none,format=raw,id=sf \
        -device usb-storage,bus=xhci.0,drive=sf -kernel "$q/Image" \
        -append "console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/usr/lib/systemd/systemd systemd.unit=$target systemd.show_status=1 systemd.log_target=console loglevel=5" \
        > "$log" 2>&1
}
boot "$evidence/hvf-seed.log" 85 marble-polish-seed.service
tr -d '\r' < "$evidence/hvf-seed.log" | grep -E '(^|: )polish_seed=passed$'
boot "$evidence/hvf-boot.log" 140 marble-polish-check.service
tr -d '\r' < "$evidence/hvf-boot.log" | grep -E '(^|: )MARBLE_POLISH_QEMU_PASS$'
