#!/bin/sh
# Run the original WLAN HAL in the active development container.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_r35_wlan=blocked|reason=%s\n' "$1" >&2
    exit 1
}

managed=no
case "$#:${1:-}" in
    1:--managed)
        managed=yes
        boot=$(cat /proc/sys/kernel/random/boot_id)
        bundle=/usr/libexec/marble-halium-wlan-station
        runtime=/run/marble-halium-wlan-station
        ;;
    2:*)
        boot=$1
        bundle=$2
        runtime=$bundle
        ;;
    *) fail arguments ;;
esac
bb=/marble-net/.watchdog/busybox
read -r run profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ] || fail boot-profile
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] &&
    [ -s /marble-net/sidecar-root ] && [ -f /run/marble-halium-dedicated-kernel ] || fail boot-identity
[ "$(findmnt -nr -o FSTYPE --target "$runtime")" = tmpfs ] || fail runtime-mount
if [ "$managed" = yes ]; then
    root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
    case "$root" in /dev/loop[0-9]*' ext4') ;; *) fail sidecar-required ;; esac
    [ "$(findmnt -nr -o SOURCE,FSTYPE --target "$bundle")" = "$root" ] || fail bundle-mount
fi
(cd "$bundle"; sha256sum -c SHA256SUMS)
pid=$(lxc-info -n android -pH)
case "$pid" in ''|*[!0-9]*|0|1) fail binder-session ;; esac
systemctl is-active --quiet droid-hal-init.service || fail binder-session
android() { "$bb" timeout -k 2 8 lxc-attach -n android --clear-env -- "$@" </dev/null; }
ad_net() { nsenter -t "$pid" -n -- "$@"; }
management_live() { [ "$managed" = yes ] || [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]; }

pci=/sys/bus/pci/devices/0000:01:00.0
[ "$(cat "$pci/vendor"):$(cat "$pci/device")" = 0x17cb:0x1103 ] &&
    [ "$(basename "$(readlink -f "$pci/driver")")" = ath11k_pci ] || fail wlan-driver
set -- "$pci"/net/*
[ "$#" = 1 ] && [ -d "$1" ] || fail wlan-interface
iface=${1##*/}
phy=$(cat "$1/phy80211/name")
case "$iface:$phy" in wlp[0-9]*:phy[0-9]*) ;; *) fail wlan-interface ;; esac
[ -z "$(ip -o -4 address show dev "$iface" scope global)" ] || fail existing-wlan-lease
[ ! -e /dev/wlan ] && [ ! -d /sys/module/marble_wlan_state ] || fail existing-wlan-state-driver
android /system/bin/lshal list -i 2>/dev/null | grep -q 'android.hardware.wifi.*::IWifi/default' && fail existing-vendor-wlan
management_live || fail management-usb

loaded=no
attached=no
renamed=no
moved=no
restore_wifi_power=no
station_process=
guest_phy="phy#${phy#phy}"
binary=/vendor/bin/hw/android.hardware.wifi@1.0-service

connman_wifi()
{
    method=$1
    shift
    gdbus call --system --timeout 5 --dest net.connman --object-path /net/connman/technology/wifi \
        --method "net.connman.Technology.$method" "$@"
}

cleanup()
{
    result=$?
    trap - EXIT HUP INT TERM
    if [ -s "$runtime/vendor-wlan.pid" ]; then
        read -r vendor_pid < "$runtime/vendor-wlan.pid"
        case "$vendor_pid" in
            ''|*[!0-9]*) result=1 ;;
            *) if [ "$(android /system/bin/readlink "/proc/$vendor_pid/exe" || :)" = "$binary" ]; then
                   android /system/bin/kill -TERM "$vendor_pid" || result=1
               fi ;;
        esac
    fi
    if [ "$moved" = yes ]; then
        ad_net ip link set wlan0 down 2>/dev/null || :
        ad_net iw "$guest_phy" set netns 1 || result=1
    fi
    if [ "$renamed" = yes ]; then
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            [ -d "$pci/net/$iface" ] && break
            if [ -d "$pci/net/wlan0" ]; then
                ip link set wlan0 down && ip link set wlan0 name "$iface" || result=1
                break
            fi
            sleep 1
        done
        [ -d "$pci/net/$iface" ] || result=1
    fi
    if [ "$attached" = yes ]; then lxc-device -n android del /dev/wlan || result=1; fi
    if [ "$loaded" = yes ]; then "$bb" rmmod marble_wlan_state || result=1; fi
    if [ "$restore_wifi_power" = yes ]; then
        for _ in 1 2 3 4 5 6; do
            if connman_wifi SetProperty Powered '<false>' >/dev/null 2>&1; then break; fi
            sleep 1
        done
        if connman_wifi GetProperties | grep -Fq "'Powered': <false>"; then
            printf 'marble_wlan_power=restored|powered=false\n'
        else
            result=1
        fi
    fi
    management_live || result=1
    [ "$(lxc-info -n android -pH)" = "$pid" ] || result=1
    printf 'marble_r35_wlan_cleanup|boot_id=%s|status=%s\n' "$boot" "$result"
    exit "$result"
}
trap cleanup EXIT
if [ "$managed" = yes ]; then
    stop_station()
    {
        trap '' HUP INT TERM
        : > "$runtime/stop"
        if [ -n "$station_process" ]; then wait "$station_process" || :; fi
        exit 0
    }
    trap stop_station HUP INT TERM
else
    trap 'exit 1' HUP INT TERM
fi

"$bb" timeout -k 1 15 systemctl start connman.service || fail connman-start
for _ in 1 2 3 4 5 6; do
    if state=$(connman_wifi GetProperties 2>/dev/null); then break; fi
    sleep 1
done
case "$state" in
    *"'Powered': <true>"*) ;;
    *"'Powered': <false>"*)
        restore_wifi_power=yes
        connman_wifi SetProperty Powered '<true>' >/dev/null || fail connman-wifi-power
        ;;
    *) fail connman-wifi-technology ;;
esac
set -- "$pci/net/$iface/phy80211"/rfkill*
[ "$#" -eq 1 ] && [ -r "$1/soft" ] || fail wlan-rfkill
for _ in 1 2 3 4 5 6; do
    if [ "$(cat "$1/soft")" = 0 ]; then break; fi
    sleep 1
done
[ "$(cat "$1/soft"):$(cat "$1/hard")" = 0:0 ] || fail wlan-rfkill
printf 'marble_wlan_power=ready|scope=stock-connman\n'

"$bb" insmod "$bundle/marble_wlan_state.ko"
loaded=yes
[ -c /dev/wlan ] || fail wlan-state-node
lxc-device -n android add /dev/wlan
attached=yes
android /system/bin/sh -c 'test -c /dev/wlan && chown 1010:1010 /dev/wlan && chmod 0660 /dev/wlan' || fail guest-wlan-state-node
ip link set "$iface" down
ip link set "$iface" name wlan0
renamed=yes
iw phy "$phy" set netns "$pid" || fail wlan-namespace-transfer
moved=yes
phy_id=$(ad_net iw dev wlan0 info | awk '$1=="wiphy" && $2 ~ /^[0-9]+$/ {print $2}')
[ -n "$phy_id" ] || fail guest-wlan-interface
guest_phy="phy#$phy_id"
android /system/bin/setprop wifi.interface wlan0
# Expand the PID and arguments in Android's shell.
# shellcheck disable=SC2016
lxc-attach -n android --clear-env -- /system/bin/sh -c 'printf "%s\n" "$$"; exec "$1"' sh "$binary" \
    > "$runtime/vendor-wlan.pid" 2> "$runtime/vendor-wlan.stderr" </dev/null &
for _ in $(seq 1 12); do
    if android /system/bin/lshal list -i 2>/dev/null | grep -Fxq 'android.hardware.wifi@1.5::IWifi/default'; then break; fi
    sleep 1
done
android /system/bin/lshal list -i 2>/dev/null | grep -Fxq 'android.hardware.wifi@1.5::IWifi/default' || fail vendor-wifi-registration
printf 'marble_r35_vendor_wifi=ready|scope=stock-hidl|android_pid=%s|iface=wlan0\n' "$pid"
export MARBLE_WIFI_EXPECTED_RUN="$run"
export MARBLE_WIFI_MANAGED="$managed" MARBLE_WIFI_RUNTIME="$runtime"
if [ "$managed" = yes ]; then
    export MARBLE_WIFI_MAIN_PID=$$
    "$bundle/probe-hidl-wifi" --sta "$bundle/phone-halium-wlan-associate.sh" &
    station_process=$!
    wait "$station_process"
else
    "$bb" timeout -k 2 120 "$bundle/probe-hidl-wifi" --sta "$bundle/test-sailfish-uplink.sh"
fi
