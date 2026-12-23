#!/bin/sh
set -eu

bb() { /android/marble-initrd/busybox "$@"; }
# shellcheck source=/dev/null
. /etc/sailfish-release
IFS= read -r run_id < /android/marble-initrd/usb-probe-id
IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
IFS= read -r init < /proc/1/comm
release=$(bb uname -r)
[ "$ID" = sailfishos ] && [ "$VERSION_ID" = 5.3.0.26 ] && [ "$init" = systemd ] && [ "$release" = 7.2.8 ]
board=other
if bb tr '\000' '\n' < /sys/firmware/devicetree/base/compatible | bb grep -Fxq xiaomi,marble; then
    board=marble
fi
status="marble_mainline_ram=ready|id=$run_id|boot_id=$boot_id|kernel=$release|board=$board|sailfish=$VERSION_ID|pid1=$init"
printf '%s\n' "$status" > /marble-net/www/status.new
bb mv /marble-net/www/status.new /marble-net/www/status
printf '<5>%s\n' "$status" >/dev/kmsg
if [ -c /dev/pmsg0 ]; then printf '%s\n' "$status" >/dev/pmsg0 || :; fi
