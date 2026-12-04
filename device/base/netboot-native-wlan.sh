#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
case "$#:${1:-}" in
    0:|1:--prepare) ;;
    *) exit 2 ;;
esac

cd /marble-native-wlan
test "$(cat kernel.release)" = "$(uname -r)"
if [ ! -f /run/marble-native-wlan-prepared ]; then
    "$bb" sha256sum -c SHA256SUMS >/dev/null
    mkdir -p /lib/firmware
    cp -a firmware/. /lib/firmware/
    while IFS= read -r file; do
        module=$(printf '%s' "${file%.ko}" | tr '-' '_')
        if [ ! -d "/sys/module/$module" ]; then
            "$bb" insmod "modules/$file"
        fi
    done < modules.load
fi

device=/sys/bus/pci/devices/0000:01:00.0
test "$(cat "$device/vendor")" = 0x17cb
test "$(cat "$device/device")" = 0x1103
test "$(basename "$(readlink "$device/driver")")" = cnss_pci
: > /run/marble-native-wlan-prepared
if [ "${1:-}" = --prepare ]; then
    drv_channel=absent
    for entry in /sys/bus/rpmsg/devices/*:glink-edge.pcie_drv.*; do
        if [ -e "$entry" ]; then drv_channel=present; break; fi
    done
    printf 'marble_wlan_prepare=ready|pci=0000:01:00.0|driver=cnss_pci|drv_channel=%s\n' "$drv_channel"
    exit 0
fi

printf '1\n' > /sys/kernel/cnss/fs_ready

interface=
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    managed=$(iw dev | awk '/Interface / {current=$2} /type managed/ {print current}')
    for candidate in $managed; do
        if [ "$(readlink -f "/sys/class/net/$candidate/device")" = "$(readlink -f "$device")" ]; then
            interface=$candidate
            break
        fi
    done
    if [ -n "$interface" ]; then break; fi
    sleep 1
done
test -n "$interface"
printf 'marble_wlan_interface=ready|name=%s\n' "$interface"

if [ ! -c /dev/rfkill ]; then
    IFS=: read -r major minor < /sys/class/misc/rfkill/dev
    "$bb" mknod -m 0600 /dev/rfkill c "$major" "$minor"
fi
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
wpa=
connman=
cleanup()
{
    for pid in "$connman" "$wpa"; do
        if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || :; fi
    done
}
trap cleanup EXIT
trap 'exit 1' INT TERM

has_owner()
{
    dbus-send --system --reply-timeout=1500 --print-reply --dest=org.freedesktop.DBus / \
        org.freedesktop.DBus.NameHasOwner "string:$1" | grep -q 'boolean true'
}
wait_owner()
{
    for _ in 1 2 3 4 5; do
        if has_owner "$1"; then return 0; fi
        sleep 1
    done
    return 1
}
if ! has_owner fi.w1.wpa_supplicant1; then
    /usr/sbin/wpa_supplicant -u &
    wpa=$!
fi
wait_owner fi.w1.wpa_supplicant1
if ! has_owner net.connman; then
    mkdir -p /var/lib/connman
    printf '%s\n' '[General]' 'AllowHostnameUpdates=false' 'EnableOnlineCheck=false' > /run/marble-connman.conf
    # Manage only WLAN; USB ECM remains configured by the boot environment.
    /usr/sbin/connmand --nodaemon --nodnsproxy --device="$interface" --config=/run/marble-connman.conf &
    connman=$!
fi
wait_owner net.connman
powered()
{
    busctl --system --timeout=3s call net.connman /net/connman/technology/wifi net.connman.Technology \
        GetProperties | grep -q '"Powered" b true'
}
if ! powered; then
    busctl --system --timeout=12s call net.connman /net/connman/technology/wifi net.connman.Technology \
        SetProperty sv Powered b true || powered
fi
powered
printf 'marble_wlan_connman=ready|interface=%s\n' "$interface"
if [ -n "$connman" ]; then wait "$connman"; fi
