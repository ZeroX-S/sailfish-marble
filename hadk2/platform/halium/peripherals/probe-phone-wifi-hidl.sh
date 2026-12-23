#!/bin/sh
# Exercise the stock Wi-Fi HAL against the physical WLAN in a Marble RAM boot.
set -eu

[ "$#" -eq 2 ] || [ "$#" -eq 3 ] || {
    printf 'Usage: %s VERIFIED_BUNDLE RUN_ID [--sta]\n' "$0" >&2
    exit 2
}
bundle=$1
run=$2
case "${3:-}" in ''|--sta) ;; *) exit 2 ;; esac
bb=/marble-net/.watchdog/busybox
config=/usr/share/marble-halium/android.conf
rc=/vendor/etc/init/android.hardware.wifi@1.0-service.rc
service=vendor.wifi_hal_legacy

fail()
{
    printf 'marble_vendor_wifi=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$(cat /marble-net/mainline-identity)" = "$run physical marble" ] &&
    [ "$(findmnt -nr -o FSTYPE --target /)" = tmpfs ] &&
    [ "$(findmnt -nr -o FSTYPE --target "$bundle")" = tmpfs ] &&
    [ -f /marble-net/session-kept ] || fail ram-session
boot=$(cat /proc/sys/kernel/random/boot_id)
(cd "$bundle"; sha256sum -c SHA256SUMS)
usb()
{
    [ "$(cat /config/usb_gadget/marble_witness/UDC)" = a600000.usb ] &&
        [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]
}
usb || fail usb-transport
dev=/sys/bus/pci/devices/0000:01:00.0
[ "$(cat "$dev/vendor"):$(cat "$dev/device")" = 0x17cb:0x1103 ] &&
    [ "$(basename "$(readlink -f "$dev/driver")")" = ath11k_pci ] || fail no-supported-wlan
set -- "$dev"/net/*
[ "$#" -eq 1 ] && [ -d "$1" ] || fail wlan-interface-count
iface=${1##*/}
phy=$(cat "$1/phy80211/name")
case "$iface:$phy" in wlp[0-9]*:phy[0-9]*|wlan0:phy[0-9]*) ;; *) fail unexpected-wlan ;; esac
services() { "$bb" timeout -k 2 48 systemctl "$@"; }
android() { "$bb" timeout -k 2 8 lxc-attach -n android --clear-env -- "$@" </dev/null; }
changed=no
moved=no
renamed=no
mounted=no
module=no
restore()
{
    status=$?
    trap - EXIT HUP INT TERM
    restored=0
    if [ "$moved" = yes ]; then
        nsenter -t "$pid" -n ip link set wlan0 down 2>/dev/null || :
        nsenter -t "$pid" -n iw phy "$guest_phy" set netns 1 2>/dev/null || :
    fi
    if [ "$changed" = yes ]; then
        services stop droid-hal-init.service mount-android.service || restored=1
        cp -p -- "$bundle/original.conf" "$config" || restored=1
    fi
    if [ "$renamed" = yes ] && [ ! -d "/sys/class/net/$iface" ]; then
        for _ in 1 2 3 4 5; do
            [ ! -d /sys/class/net/wlan0 ] || break
            sleep 1
        done
        ip link set wlan0 name "$iface" || restored=1
    fi
    if [ "$mounted" = yes ]; then umount "$bundle/expose" || restored=1; fi
    if [ "$module" = yes ]; then "$bb" rmmod marble_wlan_state || restored=1; fi
    if [ "$changed" = yes ]; then
        services start droid-hal-init.service || restored=1
        cmp -s "$bundle/original.conf" "$config" || restored=1
    fi
    [ -d "$dev/net/$iface" ] || restored=1
    usb || restored=1
    printf 'marble_vendor_wifi_cleanup|probe_exit=%s|restore_exit=%s\n' "$status" "$restored"
    if [ "$restored" != 0 ]; then status=1; fi
    exit "$status"
}
trap restore EXIT
trap 'exit 1' HUP INT TERM

[ "$(grep -c '^    capabilities NET_ADMIN NET_RAW SYS_MODULE$' "$rc")" = 1 ] ||
    fail unexpected-vendor-init
sed 's/^    capabilities NET_ADMIN NET_RAW SYS_MODULE$/    capabilities NET_ADMIN NET_RAW/' "$rc" > "$bundle/wifi.rc"
chmod 0644 "$bundle/wifi.rc"
cp -p -- "$config" "$bundle/original.conf"
cp -p -- "$config" "$bundle/candidate.conf"
printf 'lxc.mount.entry = %s/wifi.rc %s none bind,ro 0 0\n' "$bundle" "${rc#/}" >> "$bundle/candidate.conf"
if [ -r "$bundle/marble_wlan_state.ko" ]; then
    [ ! -d /sys/module/marble_wlan_state ] && [ ! -e /dev/wlan ] || fail existing-driver-state-node
    "$bb" timeout -k 2 10 "$bb" insmod "$bundle/marble_wlan_state.ko"
    module=yes
    IFS=: read -r major minor < /sys/class/misc/wlan/dev
    case "$major:$minor" in :*|*:|*[!0-9:]*) fail invalid-wlan-device ;; esac
    mkdir "$bundle/expose"
    mount -t tmpfs -o dev,nosuid,noexec,size=64k,mode=0755 tmpfs "$bundle/expose"
    mounted=yes
    "$bb" mknod -m 0660 "$bundle/expose/wlan" c "$major" "$minor"
    chown 1010:1010 "$bundle/expose/wlan"
    {
        printf 'lxc.cgroup.devices.allow = c %s:%s rw\n' "$major" "$minor"
        printf 'lxc.cgroup2.devices.allow = c %s:%s rw\n' "$major" "$minor"
        printf 'lxc.mount.entry = %s/expose/wlan dev/wlan none bind,create=file 0 0\n' "$bundle"
    } >> "$bundle/candidate.conf"
fi
services stop droid-hal-init.service mount-android.service
[ "$(lxc-info -n android -sH)" = STOPPED ] && [ ! -e /run/marble-halium ] || fail stop-container
changed=yes
cp -p -- "$bundle/candidate.conf" "$config"
services start droid-hal-init.service
pid=$(lxc-info -n android -pH)
[ "$pid" -gt 1 ] && [ -e "/proc/$pid/ns/net" ] &&
    [ "$(readlink "/proc/$pid/ns/net")" != "$(readlink /proc/1/ns/net)" ] ||
    fail container-network-namespace
ip link set "$iface" down
if [ "$iface" != wlan0 ]; then
    ip link set "$iface" name wlan0
    renamed=yes
fi
guest_phy=$phy
iw phy "$phy" set netns "$pid" || fail wlan-namespace-transfer
moved=yes
phy_id=$(nsenter -t "$pid" -n iw dev wlan0 info | awk '$1=="wiphy" && $2 ~ /^[0-9]+$/ {print $2}')
[ -n "$phy_id" ] || fail missing-wlan0
guest_phy=phy$phy_id
usb || fail usb-transport-after-transfer
printf 'marble_vendor_wifi_namespace=ready|driver=ath11k_pci|iface=wlan0|boot_id=%s\n' "$boot"

android /system/bin/setprop wifi.interface wlan0
android /system/bin/setprop ctl.start "$service"
attempt=0
until [ "$(android /system/bin/getprop "init.svc.$service" || :)" = running ]; do
    [ "$attempt" -lt 8 ] || fail wifi-service-start
    attempt=$((attempt + 1))
    sleep 1
done
attempt=0
until android /system/bin/lshal list -i 2>/dev/null | grep -Fxq 'android.hardware.wifi@1.5::IWifi/default'; do
    [ "$attempt" -lt 7 ] || fail missing-vendor-hidl-service
    attempt=$((attempt + 1))
    sleep 1
done
ret=0
if [ "$#" -eq 3 ]; then
    "$bb" timeout -k 2 22 "$bundle/probe-hidl-wifi" --sta || ret=$?
else
    "$bb" timeout -k 2 22 "$bundle/probe-hidl-wifi" || ret=$?
fi
android /system/bin/logcat -d -t 2600 |
    grep -Ei 'WifiHAL|WifiVendorHal|wifi hal|WifiLegacyHal|wlan.driver|wifi.*(error|fail)' | tail -65 || :
dmesg | grep -F 'Android Wi-Fi HAL requested' | tail -8 || :
exit "$ret"
