#!/android/marble-initrd/busybox sh
# Early RAM-only handoff to Sailfish systemd. No physical drives are mounted.
set -eu

bb() { /android/marble-initrd/busybox "$@"; }
bb mount -t proc proc /proc
bb mount -t sysfs sysfs /sys
bb mount -t devtmpfs devtmpfs /dev
bb mkdir -p /run /marble-net/www
IFS= read -r run_id < /android/marble-initrd/usb-probe-id
IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
trace()
{
    message="marble_mainline_early=$1|id=$run_id|boot_id=$boot_id|kernel=$(bb uname -r)"
    printf '<5>%s\n' "$message" > /dev/kmsg
    if [ -c /dev/pmsg0 ]; then printf '%s\n' "$message" > /dev/pmsg0 || :; fi
}
trace entered-init
(
    bb sleep 85
    bb reboot -nf
) </dev/null >/dev/null 2>&1 &

if bb tr '\000' '\n' < /sys/firmware/devicetree/base/compatible | bb grep -Fxq xiaomi,marble; then
    while IFS= read -r mod; do
        if ! bb modprobe "$mod"; then printf '<4>marble_mainline_module=failed|module=%s\n' "$mod" >/dev/kmsg; fi
    done < /android/marble-initrd/usb-modules.load
    for role in /sys/class/usb_role/a600000*/role; do
        [ -w "$role" ] || continue
        printf 'device\n' > "$role" || :
    done
    if ! /android/marble-initrd/usb-witness netkeep; then
        trace usb-unavailable
    fi
fi

trace starting-systemd
exec /usr/lib/systemd/systemd
