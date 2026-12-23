#!/bin/sh
# Query the original vendor USB port service in a verified Halium RAM boot.
set -eu

[ "$#" -eq 4 ] || {
    printf 'Usage: %s {physical|qemu-virtio} RUN_ID BOOT_ID VERIFIED_BUNDLE\n' "$0" >&2
    exit 2
}
profile=$1
run=$2
boot=$3
bundle=$4
bb=/marble-net/.watchdog/busybox
config=/usr/share/marble-halium/android.conf
rc=/vendor/etc/init/android.hardware.usb@1.2-service-qti.rc
binary=/vendor/bin/hw/android.hardware.usb@1.2-service-qti
original_service=vendor.usb-hal-1-2
service=vendor.marble-usb-hal-1-2

fail()
{
    printf 'marble_vendor_usb=blocked|reason=%s\n' "$1" >&2
    exit 1
}

case "$profile" in
    physical) board=marble ;;
    qemu-virtio) board=other ;;
    *) fail profile ;;
esac
[ "$(cat /marble-net/mainline-identity)" = "$run $profile $board" ] &&
    [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] &&
    [ "$(findmnt -nr -o FSTYPE --target /)" = tmpfs ] &&
    [ "$(findmnt -nr -o FSTYPE --target "$bundle")" = tmpfs ] &&
    [ -f /marble-net/session-kept ] || fail ram-session
(cd "$bundle"; sha256sum -c SHA256SUMS)
services() { "$bb" timeout -k 2 48 systemctl "$@"; }
android() { "$bb" timeout -k 2 9 lxc-attach -n android --clear-env -- "$@" </dev/null; }
usb_transport()
{
    [ "$profile" != physical ] || {
        [ "$(cat /config/usb_gadget/marble_witness/UDC)" = a600000.usb ] &&
            [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]
    }
}
usb_transport || fail usb-control-session
changed=no
restore()
{
    status=$?
    trap - EXIT HUP INT TERM
    restored=0
    if [ "$changed" = yes ]; then
        services stop droid-hal-init.service mount-android.service || restored=1
        cp -p -- "$bundle/original.conf" "$config" || restored=1
        services start droid-hal-init.service || restored=1
        cmp -s "$bundle/original.conf" "$config" || restored=1
    fi
    usb_transport || restored=1
    printf 'marble_vendor_usb_cleanup|probe_exit=%s|restore_exit=%s\n' "$status" "$restored"
    if [ "$restored" != 0 ]; then status=1; fi
    exit "$status"
}
trap restore EXIT
trap 'exit 1' HUP INT TERM

grep -Eq "(ignored duplicate definition of service '$original_service'|service '$original_service' overrides another service across the treble boundary)" /marble-net/android-kmsg/capture ||
    fail duplicate-service-not-observed
declaration="service $original_service $binary"
[ "$(grep -Fxc "$declaration" "$rc")" = 1 ] &&
    ! grep -Eq '^[[:space:]]+override[[:space:]]*$' "$rc" || fail unexpected-stock-usb-rc
awk -v declaration="$declaration" -v adapted="service $service $binary" '
    $0 == declaration { print adapted; next }
    { print }
' "$rc" > "$bundle/usb.rc"
chmod 0644 "$bundle/usb.rc"
cp -p -- "$config" "$bundle/original.conf"
cp -p -- "$config" "$bundle/candidate.conf"
printf 'lxc.mount.entry = %s/usb.rc %s none bind,ro 0 0\n' "$bundle" "${rc#/}" >> "$bundle/candidate.conf"
grep -A30 'Parsing file /system/etc/init/usbd.rc' /marble-net/android-kmsg/capture |
    grep -E "usb.*rc|duplicate definition" | head -18 || :

services stop droid-hal-init.service mount-android.service
[ "$(lxc-info -n android -sH)" = STOPPED ] && [ ! -e /run/marble-halium ] || fail stop-container
changed=yes
cp -p -- "$bundle/candidate.conf" "$config"
services start droid-hal-init.service
android /system/bin/setprop ctl.start "$service" || fail ctl-start
attempt=0
until [ "$(android /system/bin/getprop "init.svc.$service" || :)" = running ]; do
    [ "$attempt" -lt 8 ] || fail service-start
    attempt=$((attempt + 1))
    sleep 1
done
android /system/bin/lshal list -i 2>/dev/null | grep -Fxq 'android.hardware.usb@1.2::IUsb/default' ||
    fail missing-vendor-hidl-service
init_pid=$(lxc-info -n android -pH)
pid_namespace=$(readlink "/proc/$init_pid/ns/pid")
actual=
for process in /proc/[0-9]*; do
    exe=$(readlink "$process/exe" 2>/dev/null) || continue
    case "$exe" in *"$binary") ;; *) continue ;; esac
    [ "$(readlink "$process/ns/pid")" = "$pid_namespace" ] || continue
    actual=${process##*/}
    break
done
[ -n "$actual" ] || fail stock-service-executable
printf 'marble_vendor_usb=ready|scope=stock-hidl-registration|profile=%s|pid=%s\n' "$profile" "$actual"
usb_transport || fail usb-control-session-after-start
result=0
"$bb" timeout -k 2 14 "$bundle/probe-hidl-usb" || result=$?
android /system/bin/logcat -d -t 1700 | grep -Ei '(usb@gadget|android.hardware.usb|usbhal|UsbPort|PortStatus)' | tail -30 || :
if [ "$profile" = physical ]; then exit "$result"; fi
exit 0
