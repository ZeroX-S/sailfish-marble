#!/probe-bin/busybox sh

bb() { /probe-bin/busybox "$@"; }

bb mkdir -p /dev /proc /sys /config
[ -c /dev/null ] || bb mknod -m 666 /dev/null c 1 3
[ -c /dev/console ] || bb mknod /dev/console c 5 1
[ -c /dev/kmsg ] || bb mknod /dev/kmsg c 1 11
probe_id=$(bb cat /probe-id)

trace() {
    line="marble-ramdisk|phase=$1|id=$probe_id"
    printf '%s\n' "$line" >/dev/console 2>/dev/null || :
    printf '<6>%s\n' "$line" >/dev/kmsg 2>/dev/null || :
}

trace init
# BusyBox ash opens /dev/null for an asynchronous command before it starts.
(bb sleep 90; trace watchdog-reboot; bb reboot -nf) &
bb mount -t proc proc /proc || { trace proc-failed; bb sleep 120; }
bb mount -t sysfs sysfs /sys || { trace sysfs-failed; bb sleep 120; }
bb mount -t configfs configfs /config || { trace configfs-failed; bb sleep 120; }
release=$(bb uname -r)
boot_id=$(bb cat /proc/sys/kernel/random/boot_id)
sailfish_runtime=absent
if [ -x /sailfish/bin/sh ]; then
    if runtime=$(bb chroot /sailfish /bin/sh -c '
        . /etc/sailfish-release
        [ "$ID" = sailfishos ] || exit 1
        printf "%s" "$VERSION_ID"
    '); then
        sailfish_runtime=$runtime
        trace "sailfish-runtime-$runtime"
    else
        sailfish_runtime=failed
        trace sailfish-runtime-failed
    fi
fi

if [ -f /lib/modules/modules.dep ]; then
    [ -e "/lib/modules/$release" ] || bb ln -s . "/lib/modules/$release"
    while IFS= read -r module; do
        bb modprobe "$module" 2>/dev/null || trace "module-$module-unavailable"
    done < /probe-modules
fi

udc=a600000.dwc3
for attempt in 1 2 3 4 5 6 7 8 9 10; do
    [ -e "/sys/class/udc/$udc" ] && break
    bb sleep 1
done
[ -e "/sys/class/udc/$udc" ] || { trace udc-unavailable; bb sleep 120; }

setup_usb() {
    gadget=/config/usb_gadget/marble_probe
    mode="/sys/class/udc/$udc/device/../mode"
    if [ -w "$mode" ]; then
        if printf 'peripheral\n' > "$mode"; then
            trace peripheral-mode
        else
            trace peripheral-mode-failed
        fi
    fi
    bb mkdir "$gadget" &&
    printf '0x18d1\n' > "$gadget/idVendor" &&
    printf '0xd001\n' > "$gadget/idProduct" &&
    printf '0x0200\n' > "$gadget/bcdUSB" &&
    bb mkdir "$gadget/strings/0x409" &&
    printf 'marble-ramdisk-%s\n' "$probe_id" > "$gadget/strings/0x409/serialnumber" &&
    printf 'Sailfish port diagnostics\n' > "$gadget/strings/0x409/manufacturer" &&
    printf 'marble RAM probe\n' > "$gadget/strings/0x409/product" &&
    bb mkdir "$gadget/configs/c.1" "$gadget/functions/acm.GS0" &&
    bb ln -s "$gadget/functions/acm.GS0" "$gadget/configs/c.1/acm.GS0" &&
    printf '%s\n' "$udc" > "$gadget/UDC"
}

setup_usb || { trace bind-failed; bb sleep 120; }
trace udc-bound
for attempt in 1 2 3 4 5; do
    [ -r /sys/class/tty/ttyGS0/dev ] && break
    bb sleep 1
done
if IFS=: read -r major minor < /sys/class/tty/ttyGS0/dev; then
    [ -c /dev/ttyGS0 ] || bb mknod /dev/ttyGS0 c "$major" "$minor"
else
    trace acm-node-unavailable
    bb sleep 120
fi

while :; do
    printf 'marble-ramdisk|phase=usb|id=%s|boot_id=%s|kernel=%s|udc=%s|sailfish_runtime=%s\n' \
        "$probe_id" "$boot_id" "$release" "$udc" "$sailfish_runtime" >/dev/ttyGS0 2>/dev/null || :
    bb sleep 1
done
