#!/bin/sh
# Prepare and release the gadget used by the stock Sailfish daemon.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_usb_moded_prepare=blocked|reason=%s\n' "$1" >&2
    exit 1
}

action=prepare
if [ "${1:-}" = --release ]; then
    action=release
    shift
fi
case "$#:$*" in
    0:)
        compatible=/proc/device-tree/compatible
        [ -r "$compatible" ] && tr '\000' '\n' < "$compatible" | grep -Fxq xiaomi,marble ||
            fail board-identity
        udc=a600000.usb
        ;;
    1:--qemu)
        read -r _ profile board < /marble-net/mainline-identity || fail runtime-identity
        [ "$profile:$board" = qemu-virtio:other ] || fail runtime-identity
        udc=dummy_udc.0
        ;;
    *) fail unexpected-arguments ;;
esac
gadgets=/config/usb_gadget
gadget=$gadgets/g1
state=/run/marble-usb-moded-gadget
if [ "$action" = release ] && [ ! -e "$state" ]; then exit 0; fi
[ -d "$gadgets" ] && [ "$(findmnt -nr -o FSTYPE --target "$gadgets")" = configfs ] ||
    fail missing-gadget-configfs

owned_gadget()
{
    [ -f "$state" ] && [ ! -L "$state" ] && [ -d "$gadget" ] &&
        [ "$(cat "$state")" = "$udc $(stat -c '%d:%i' "$gadget")" ]
}

release_mtp()
{
    link=$gadget/configs/b.1/ffs.mtp
    [ -L "$link" ] || return 0
    case "$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /dev/mtp || :)" in
        'mtp functionfs')
            # usb-moded mounts FunctionFS with the session UID as its group.
            uid=$(stat -c '%g' /dev/mtp/ep0) || fail mtp-owner
            runtime=/run/user/$uid
            if [ -S "$runtime/systemd/private" ]; then
                user=$(getent passwd "$uid" | cut -d : -f1)
                [ "$uid" -ne 0 ] && [ -n "$user" ] || fail mtp-owner
                runuser -u "$user" -- env XDG_RUNTIME_DIR="$runtime" \
                    DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/dbus/user_bus_socket" \
                    systemctl --user stop buteo-mtp.service || fail mtp-service-stop
            fi
            umount /dev/mtp || fail mtp-unmount
            ;;
        '') ;;
        *) fail unexpected-mtp-mount ;;
    esac
    rm -- "$link" || fail mtp-unlink
}

if [ "$action" = release ]; then
    owned_gadget || fail existing-gadget
    case "$(cat "$gadget/UDC")" in
        '') ;;
        "$udc") printf '\n' > "$gadget/UDC" ;;
        *) fail unexpected-udc ;;
    esac
    [ -z "$(cat "$gadget/UDC")" ] || fail udc-release
    release_mtp
    printf 'marble_usb_moded_release=ready|gadget=g1|udc=%s|binding=empty\n' "$udc"
    exit 0
fi

[ -d "/sys/class/udc/$udc" ] || fail missing-udc
for control in "$gadgets"/*/UDC; do
    [ -f "$control" ] || continue
    [ "$(cat "$control")" != "$udc" ] || fail udc-in-use
done

if [ -d "$gadget" ]; then
    owned_gadget &&
        [ -d "$gadget/configs/b.1" ] && [ -d "$gadget/strings/0x409" ] &&
        [ -z "$(cat "$gadget/UDC")" ] || fail existing-gadget
else
    [ ! -e "$state" ] || fail stale-gadget-state
    mkdir "$gadget" || fail create-gadget
    cleanup()
    {
        rc=$?
        trap - EXIT
        rm -f -- "$state"
        for directory in "$gadget/configs/b.1" "$gadget/strings/0x409" "$gadget"; do
            [ ! -d "$directory" ] || rmdir "$directory" || :
        done
        exit "$rc"
    }
    trap cleanup EXIT
    mkdir "$gadget/configs/b.1" "$gadget/strings/0x409"
    printf 'Sailfish OS\n' > "$gadget/strings/0x409/manufacturer"
    printf 'Marble Sailfish USB\n' > "$gadget/strings/0x409/product"
    printf 'marble-sailfish\n' > "$gadget/strings/0x409/serialnumber"
    printf '0\n' > "$gadget/os_desc/use"
    printf '%s %s\n' "$udc" "$(stat -c '%d:%i' "$gadget")" > "$state"
    trap - EXIT
fi
printf 'marble_usb_moded_prepare=ready|gadget=g1|udc=%s|binding=empty\n' "$udc"
