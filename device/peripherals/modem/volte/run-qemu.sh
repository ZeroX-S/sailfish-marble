#!/bin/sh
# Run from the Lima build directory with the copied root image unmounted.
set -eu

case "${1:-}" in
    stock) boot='init=/volte-stock-audit.sh'; marker=volte_stock_audit_rc=0 ;;
    mock) boot='init=/volte-mock-test.sh'; marker=volte_mock_rc=0 ;;
    units) boot='init=/usr/lib/systemd/systemd systemd.unit=volte-unit-verify.service systemd.show_status=0'; marker=volte_unit_verify_rc=0 ;;
    *) printf 'Usage: %s stock|mock|units\n' "$0" >&2; exit 2 ;;
esac

work=$(pwd -P)
tools=$work/../marble-proper-v1/tools
ota=/tmp/marble-sol-hal/ota/images
kernel=$work/../marble-core-pidns/arch/arm64/boot/Image
log=$1-qemu.log
root_image=${MARBLE_VOLTE_QEMU_IMAGE:-$work/qemu-volte.img}
LD_LIBRARY_PATH=$tools/usr/lib/aarch64-linux-gnu
export LD_LIBRARY_PATH

set -- "$tools/usr/bin/qemu-system-aarch64" -L "$tools/usr/share/qemu" \
    -machine virt,accel=tcg -cpu cortex-a57 -smp 2 -m 1500 \
    -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
    -kernel "$kernel" -append "console=ttyAMA0 root=/dev/sda rw rootwait $boot loglevel=5 oops=panic" \
    -device qemu-xhci,id=xhci,p2=8,p3=8
port=1
for entry in root:"$root_image" system:"$ota/system.img" ext:"$ota/system_ext.img" \
    vendor:"$ota/vendor.img" modem:"$ota/modem.img" dsp:"$ota/dsp.img"; do
    name=${entry%%:*}
    image=${entry#*:}
    set -- "$@" -drive "file=$image,snapshot=on,if=none,format=raw,id=$name" \
        -device "usb-storage,bus=xhci.0,drive=$name,port=$port"
    port=$((port + 1))
done

"$@" > "$log" 2>&1 &
qemu=$!
(
    sleep 120 &
    timer=$!
    trap 'kill "$timer" 2>/dev/null || :; exit' TERM
    wait "$timer" && kill -TERM "$qemu" 2>/dev/null
) &
watchdog=$!
rc=0
wait "$qemu" || rc=$?
kill "$watchdog" 2>/dev/null || :
wait "$watchdog" 2>/dev/null || :
[ "$rc" -eq 0 ] && tr -d '\r' < "$log" | grep -Fx "$marker"
