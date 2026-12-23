#!/bin/sh
# Distinguish a host-acknowledged USB-C link from a power-only Type-C attach.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C

[ -f /run/marble-halium-dedicated-kernel ] && [ -s /marble-net/sidecar-root ] || exit 1
tr '\000' '\n' < /proc/device-tree/compatible | grep -Fxq xiaomi,marble || exit 1
partner=$(stat -Lc '%d:%i' /sys/class/typec/port0-partner 2>/dev/null) || exit 1
case "$(cat /sys/class/typec/port0/data_role)" in *'[device]'*) ;; *) exit 1 ;; esac

charger=/sys/class/power_supply/ucsi-source-psy-pmic_glink.ucsi.01
[ "$(cat "$charger/online")" = 1 ] || exit 1
case "$(cat "$charger/usb_type")" in '[C]'|'[C] '*) ;; *) exit 1 ;; esac

# Gadget reconfiguration can momentarily lose the UDC link without removing
# the Type-C partner. Use only evidence from this window and this attachment.
if [ "$#" = 0 ] && [ -f /run/marble-usb-mtp-window.state ] &&
    [ -r /run/marble-usb-mtp-window.partner ] &&
    [ "$(cat /run/marble-usb-mtp-window.partner)" = "$partner" ]; then
    exit 0
fi
[ "$(cat /config/usb_gadget/g1/UDC)" = a600000.usb ] &&
    [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ] || exit 1
case "$#:${1:-}" in
    0:) ;;
    1:--observe) printf '%s\n' "$partner" ;;
    *) exit 2 ;;
esac
