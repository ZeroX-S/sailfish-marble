#!/bin/sh
# Prepare and verify the Marble mainline Wi-Fi interface via the existing USB link.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_core_wlan=blocked|reason=%s\n' "$1" >&2
    exit 1
}

case "$#:${1:-}" in
    3:--prepare|3:--prepare-halium|3:--prepare-sidecar|3:--check) ;;
    *) printf 'Usage: %s {--prepare|--prepare-halium|--prepare-sidecar} BOOT_ID BUNDLE_DIR | --check BOOT_ID HTTPS_URL\n' "$0" >&2; exit 2 ;;
esac
mode=$1
[ "$(id -u):$(uname -r)" = 0:7.2.8-marble-hadk2 ] || fail kernel-or-uid
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$2" ] || fail boot-identity
test -f /run/marble-hardware
run=$(tr -d "-" < /proc/sys/kernel/random/boot_id)
case "$run" in ''|*[!0-9a-f]*) fail invalid-run-identity ;; esac
[ -f /run/marble-hardware ] && [ -f /run/marble-hardware ] || fail ram-identity
root_device=
case "$(findmnt -nr -o FSTYPE --target /)" in
    tmpfs) [ "$mode" != --prepare-sidecar ] || fail isolated-root ;;
    ext4)
        [ -f /run/marble-hardware ] || fail isolated-root
        /usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv / root
        [ "$mode" != --prepare ] || fail expected-halium-preparation
        root_device=$(findmnt -nr -o MAJ:MIN --target /)
        [ -n "$root_device" ] || fail isolated-root
        ;;
    *) fail isolated-root ;;
esac
bb=/usr/libexec/marble-official/busybox
gadget=/config/usb_gadget/g1
control=usb0

check_usb()
{
    return 0
}

find_endpoint()
{
    endpoint=
    for dev in /sys/bus/pci/devices/*; do
        [ -r "$dev/vendor" ] && [ -r "$dev/device" ] || continue
        [ "$(cat "$dev/vendor"):$(cat "$dev/device")" = 0x17cb:0x1103 ] || continue
        [ -z "$endpoint" ] || fail multiple-wlan-endpoints
        endpoint=$dev
    done
    [ -n "$endpoint" ]
}

find_wifi()
{
    find_endpoint && [ -L "$endpoint/driver" ] || return 1
    [ "$(basename "$(readlink "$endpoint/driver")")" = ath11k_pci ] || return 1
    set -- "$endpoint/net/"*
    [ "$#" -eq 1 ] && [ -d "$1" ] || return 1
    wifi=${1##*/}
    case "$wifi" in ''|*[!A-Za-z0-9_.-]*) return 1 ;; esac
    [ "$wifi" != "$control" ] || return 1
}

load_modules()
{
    while read -r module; do
        case "$module" in modules/*.ko) ;; *) fail invalid-module-path ;; esac
        [ ! -d "/sys/module/$(printf '%s' "${module##*/}" | sed 's/\.ko$//;s/-/_/g')" ] || continue
        check_usb
        # Wave 22 + Wave A8: load verified qrtr-mhi / cfg80211 / ath11k / ath11k_pci modules (deferred s2idle cold-resume + reset guard).
        image=$module
        expected_sha=
        case "$module" in
            modules/qrtr-mhi.ko)
                image=/lib/modules/7.2.8-marble-hadk2/marble-overrides/qrtr-mhi.ko
                expected_sha=62b12e6bf7ff7ba37732da8ac1f950f1c5665508102fc8b674610b4671412696
                ;;
            modules/cfg80211.ko)
                image=/lib/modules/7.2.8-marble-hadk2/marble-overrides/cfg80211.ko
                expected_sha=d6e44f946aa663d0e3eae0c0de4bcccdabc04b2837acf978764c36029e99545d
                ;;
            modules/ath11k.ko)
                image=/lib/modules/7.2.8-marble-hadk2/updates/ath11k.ko
                expected_sha=d81a5b65474533607fb4c6eb68e8fc18fdcfc289c4a1f413bfddf4eddccc3d95
                ;;
            modules/ath11k_pci.ko)
                image=/lib/modules/7.2.8-marble-hadk2/updates/ath11k_pci.ko
                expected_sha=4aa275385a17168b7c0b4b73acc34c951994daa83c12c426db16562198f9b9ee
                ;;
        esac
        if [ -n "$expected_sha" ]; then
            [ -f "$image" ] || fail "missing-hadk2-update-${module##*/}"
            actual_sha=$(sha256sum "$image" | awk '{print $1}')
            [ "$actual_sha" = "$expected_sha" ] || fail "digest-mismatch-${module##*/}"
        fi
        "$bb" timeout -k 2 10 "$bb" insmod "$image" || fail "module-load-$module"
    done < "$1"
}

check_usb
if [ "$mode" != --check ]; then
    bundle=$(realpath "$3") || fail bundle-path
    case "$bundle" in /run/marble-core.??????) ;; *) fail bundle-path ;; esac
    [ "$(findmnt -nr -o FSTYPE --target "$bundle")" = tmpfs ] || fail bundle-not-ram
    cd "$bundle"
    sha256sum -c SHA256SUMS >/dev/null || fail bundle-digest
    exec 9>/run/marble-core-wlan.lock
    flock -n 9 || fail preparation-in-flight
    firmware=$(readlink -f /lib/firmware)
    case "$firmware" in /lib/firmware|/usr/lib/firmware) ;; *) fail firmware-path ;; esac
    private_firmware_path()
    {
        if [ -n "$root_device" ]; then
            [ "$(findmnt -nr -o MAJ:MIN --target "$1")" = "$root_device" ]
        else
            [ "$(findmnt -nr -o FSTYPE --target "$1")" = tmpfs ]
        fi
    }
    while read -r asset; do
        case "$asset" in firmware/ath11k/WCN6855/*|firmware/regulatory.db|firmware/regulatory.db.p7s) ;;
            *) fail unexpected-firmware ;;
        esac
        target=$firmware/${asset#firmware/}
        parent=${target%/*}
        existing=$parent
        while [ ! -d "$existing" ]; do existing=${existing%/*}; done
        [ "$(readlink -f "$existing")" = "$existing" ] && [ ! -L "$target" ] &&
            private_firmware_path "$existing" || fail firmware-target
        if [ -e "$target" ]; then
            cmp -s "$asset" "$target" || fail firmware-conflict
        else
            mkdir -p -- "$parent"
            install -m 0644 "$asset" "$target"
        fi
    done < firmware.list
    load_modules pcie.modules
    tries=0
    until find_endpoint; do
        [ "$tries" -lt 12 ] || fail no-pcie-endpoint
        check_usb
        tries=$((tries + 1))
        sleep 1
    done
    load_modules wifi.modules
    tries=0
    until find_wifi; do
        [ "$tries" -lt 18 ] || fail no-wlan-interface
        check_usb
        tries=$((tries + 1))
        sleep 1
    done
    if [ "$(cat "/sys/class/net/$wifi/address")" = 00:00:00:00:00:00 ]; then
        # Keep the locally administered address stable for an installed sidecar.
        seed=$2
        origin=ram-local
        if [ "$mode" = --prepare-sidecar ]; then
            read -r seed < /etc/machine-id
            origin=sidecar-local
        fi
        address=$(printf '%s\n' "$seed" | sha256sum | cut -c 1-10 | sed 's/../:&/g')
        ip link set dev "$wifi" down
        ip link set dev "$wifi" address "02$address" || fail wlan-mac
        printf 'marble_core_wlan_mac=ready|source=%s\n' "$origin"
    fi
    if [ "$mode" != --prepare ]; then
        check_usb
        printf 'marble_core_wlan=ready|scope=kernel-interface-for-halium|iface=%s|boot_id=%s\n' "$wifi" "$2"
        exit
    fi
    "$bb" timeout -k 2 16 systemctl start wpa_supplicant.service connman.service || fail connman-start
    wifi_call()
    {
        method=$1
        shift
        gdbus call --system --timeout 4 --dest net.connman \
            --object-path /net/connman/technology/wifi --method "net.connman.Technology.$method" "$@"
    }
    wifi_call SetProperty Powered '<true>' >/dev/null 2>&1 || :
    wifi_call GetProperties | grep -Fq "'Powered': <true>" || fail wifi-power
    check_usb
    printf 'marble_core_wlan=ready|scope=connection-manager|iface=%s|boot_id=%s\n' "$wifi" "$2"
    exit
fi

case "$3" in https://*) ;; *) fail expected-https-url ;; esac
find_wifi || fail no-wlan-interface
"$bb" timeout -k 1 6 iw dev "$wifi" link | grep -q '^Connected to ' || fail wlan-not-associated
ipv4=$(ip -o -4 address show dev "$wifi" scope global | awk '$3=="inet" {split($4,a,"/"); print a[1]; exit}')
[ -n "$ipv4" ] || fail missing-wlan-ipv4
ip -4 route show default dev "$wifi" | grep -q '^default via ' || fail missing-wlan-default-route
result=$("$bb" timeout -k 1 25 curl -q --noproxy '*' --proto '=https' --interface "$wifi" -4 -fSs \
    --max-time 22 -o /dev/null -w '%{local_ip} %{http_code}' -- "$3") || fail wlan-https
case "$result" in "$ipv4 2"[0-9][0-9]|"$ipv4 3"[0-9][0-9]) ;; *) fail unexpected-wlan-egress ;; esac
check_usb
printf 'marble_core_wlan=ready|scope=associated-ipv4-https|iface=%s|http=%s|usb=ecm-configured|boot_id=%s\n' \
    "$wifi" "${result##* }" "$2"
