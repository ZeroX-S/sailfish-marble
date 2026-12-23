#!/bin/sh
# Physical RAM-only handoff witness. Leave only a short volatile pstore record.
set -eu
bb=/bin/busybox
tree=/sys/firmware/devicetree/base

witness()
{
    echo "$1"
    if [ -c /dev/kmsg ]; then printf '<5>%s\n' "$1" > /dev/kmsg || :; fi
    if [ -c /dev/pmsg0 ]; then printf '%s\n' "$1" > /dev/pmsg0 || :; fi
}

finish()
{
    status=$?
    if [ "$status" -ne 0 ]; then
        witness "marble_fastboot_shim_phone=blocked|rc=$status"
    fi
    "$bb" sleep 3
    exec "$bb" reboot -f
}

trap finish EXIT
"$bb" mount -t proc proc /proc
"$bb" mount -t sysfs sysfs /sys
if [ ! -c /dev/kmsg ]; then "$bb" mount -t devtmpfs devtmpfs /dev; fi
[ "$("$bb" tr -d '\000' < "$tree/chosen/marble-fastboot-shim")" = abl-initrd-retained ]
"$bb" tr '\000' '\n' < "$tree/compatible" | "$bb" grep -Fxq xiaomi,marble
[ -s "$tree/chosen/linux,initrd-start" ] && [ -s "$tree/chosen/linux,initrd-end" ]
kernel=$("$bb" uname -r)
case "$kernel" in 7.2.8|7.2.8-*) ;; *) exit 1 ;; esac
IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
witness "marble_fastboot_shim_phone=ready|board=xiaomi,marble|kernel=$kernel|boot_id=$boot_id|initrd=abl-retained"
