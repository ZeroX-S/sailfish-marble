#!/bin/sh
# Lend the development USB controller to usb-moded and restore it on exit.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_usb_mtp_window=blocked|reason=%s\n' "$1" >&2
    exit 1
}

action=${1:-}
case "$action" in run|restore) shift ;; *) fail action ;; esac
state=/run/marble-usb-mtp-window.state
started=/run/marble-usb-mtp-window.usb-moded
host_partner=/run/marble-usb-mtp-window.partner
ucsi_supply=ucsi-source-psy-pmic_glink.ucsi.01
ucsi_path=/sys/class/power_supply/$ucsi_supply
daemon=usb-moded.service
bb=/marble-net/.watchdog/busybox
[ "$(id -u)" = 0 ] || fail user
if [ "$action" = restore ] && [ ! -e "$state" ]; then exit 0; fi
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ] || fail runtime-filesystem
read -r run profile board < /marble-net/mainline-identity || fail boot-profile
case "$run" in ''|*[!0123456789abcdef]*) fail run-id ;; esac
[ "${#run}" = 16 ] && [ -f /marble-net/session-kept ] &&
    [ -f /run/marble-halium-dedicated-kernel ] || fail development-boot
case "$#:$*:$profile:$board" in
    0::physical:marble)
        tr '\000' '\n' < /proc/device-tree/compatible | grep -Fxq xiaomi,marble ||
            fail device-tree
        udc=a600000.usb
        address=192.168.231.1/30
        ;;
    1:--qemu:qemu-virtio:other)
        udc=dummy_udc.0
        address=198.18.233.1/30
        ;;
    *) fail boot-profile ;;
esac
boot=$(cat /proc/sys/kernel/random/boot_id)
gadgets=/config/usb_gadget
witness=$gadgets/marble_witness
controller=/sys/class/udc/$udc
[ "$(findmnt -nr -o FSTYPE --target "$gadgets")" = configfs ] &&
    [ -d "$controller" ] || fail controller

exec 9>/run/marble-usb-mtp-window.lock
flock -n 9 || fail operation-in-flight
[ -r "$witness/functions/ecm.usb0/ifname" ] &&
    [ -L "$witness/configs/c.1/ecm.usb0" ] &&
    [ "$(cat "$witness/strings/0x409/serialnumber")" = "marble-usb-$run" ] ||
    fail witness-identity
identity="$boot $run $udc $(stat -c '%d:%i' "$witness")"

ecm_interface()
{
    name=$(cat "$witness/functions/ecm.usb0/ifname") || return 1
    case "$name" in ''|-*|*[!A-Za-z0-9_.:-]*) return 1 ;; esac
    printf '%s\n' "$name"
}

has_address()
{
    ip -o -4 address show dev "$1" | awk -v address="$address" '
        $4 == address { found = 1 } END { exit !found }
    '
}

controller_free()
{
    for control in "$gadgets"/*/UDC; do
        [ -r "$control" ] || continue
        [ "$(cat "$control")" != "$udc" ] || return 1
    done
}

inactive_daemon()
{
    case "$(systemctl show -p ActiveState --value "$daemon")" in
        inactive|failed) return 0 ;;
        *) return 1 ;;
    esac
}

refresh_ucsi_supply()
{
    "$bb" timeout -k 1 5 udevadm trigger --action=change \
        --subsystem-match=power_supply --sysname-match="$ucsi_supply" &&
        udevadm settle --timeout=5
}

if [ "$action" = restore ]; then
    [ -f "$state" ] && [ ! -L "$state" ] && [ "$(cat "$state")" = "$identity" ] ||
        fail handoff-identity
    result=0
    if [ -f "$started" ]; then
        "$bb" timeout -k 2 55 systemctl stop "$daemon" || result=1
        inactive_daemon || fail usb-moded-still-active
        rm -f -- "$host_partner"
        if [ "$profile" = physical ] && [ -d "$ucsi_path" ]; then
            refresh_ucsi_supply || :
        fi
    fi
    case "$(cat "$witness/UDC")" in
        "$udc") ;;
        '')
            sleep 4
            controller_free || fail controller-still-owned
            printf '%s\n' "$udc" > "$witness/UDC" || fail rebind-witness
            ;;
        *) fail unexpected-witness-binding ;;
    esac
    iface=$(ecm_interface) || fail ecm-interface
    ip link set dev "$iface" up || fail ecm-link
    if ! has_address "$iface"; then
        ip -4 address add "$address" dev "$iface" || fail ecm-address
    fi
    if [ "$(cat "$witness/UDC")" != "$udc" ] || ! has_address "$iface"; then
        fail ecm-restoration
    fi
    enumeration=$(cat "$controller/state")
    printf 'marble_usb_mtp_window=ecm-restored|boot_id=%s|run=%s|udc=%s|enumeration=%s\n' \
        "$boot" "$run" "$udc" "$enumeration"
    [ "$result" = 0 ] || fail usb-moded-cleanup
    rm -f -- "$started" "$state"
    exit 0
fi

seconds=${MARBLE_USB_MTP_SECONDS:-90}
case "$seconds" in ''|0*|*[!0-9]*|???[0-9]*) fail duration ;; esac
[ "$seconds" -ge 10 ] && [ "$seconds" -le 120 ] || fail duration
[ ! -e "$state" ] && [ ! -e "$started" ] && [ ! -e "$host_partner" ] || fail unfinished-handoff
if [ "$(systemctl show -p LoadState --value "$daemon")" != loaded ] || ! inactive_daemon; then
    fail usb-moded-unavailable
fi
iface=$(ecm_interface) || fail ecm-interface
if [ "$(cat "$witness/UDC")" != "$udc" ] || [ "$(cat "$controller/state")" != configured ] ||
    ! has_address "$iface"; then
    fail existing-ecm
fi
if [ "$profile" = physical ]; then
    [ -d "$ucsi_path" ] || fail ucsi-supply
    "$bb" timeout -k 1 5 udevadm control --reload-rules || fail udev-rules-reload
fi

# Leave time for the initiating control connection to receive its reply.
sleep 2
inactive_daemon && [ "$(cat "$witness/UDC")" = "$udc" ] || fail ownership-changed
pending=$(mktemp "$state.XXXXXXXX")
trap 'rm -f -- "$pending"' EXIT
printf '%s\n' "$identity" > "$pending"
mv -T -- "$pending" "$state"
trap - EXIT
printf '\n' > "$witness/UDC" || fail detach-witness
[ -z "$(cat "$witness/UDC")" ] || fail detach-witness
sleep 4
controller_free || fail controller-still-owned
inactive_daemon || fail ownership-changed
touch "$started"
"$bb" timeout -k 2 28 systemctl start "$daemon" || fail usb-moded-start
systemctl is-active --quiet "$daemon" || fail usb-moded-start
if [ "$profile" = physical ]; then
    partner=
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
        if partner=$(sh /usr/libexec/marble-usb-check-ucsi-data-host --observe); then
            break
        fi
        sleep 1
    done
    [ -n "$partner" ] || fail usb-host-not-configured
    printf '%s\n' "$partner" > "$host_partner"
    refresh_ucsi_supply || fail ucsi-refresh
    if ! udevadm info --query=property --path="$ucsi_path" |
        grep -Fxq POWER_SUPPLY_USB_TYPE=USB; then
        fail ucsi-host-classification
    fi
    printf 'marble_usb_mtp_window=host-configured|boot_id=%s|udc=%s|classification=usb\n' "$boot" "$udc"
fi
printf 'marble_usb_mtp_window=usb-moded-active|boot_id=%s|run=%s|udc=%s|seconds=%s\n' \
    "$boot" "$run" "$udc" "$seconds"
sleep "$seconds"
