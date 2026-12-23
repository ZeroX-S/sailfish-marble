#!/android/marble-initrd/busybox sh

bb() { /android/marble-initrd/busybox "$@"; }
mode=${1:-preflight}
udc=${2:-a600000.dwc3}
case "$udc" in
    a600000.dwc3) controller=a600000.ssusb ;;
    a600000.usb) controller=$udc ;;
    *) exit 2 ;;
esac
gadget=/config/usb_gadget/marble_witness

trace()
{
    printf '<5>marble-usb-witness|%s\n' "$*" >/dev/kmsg 2>/dev/null || :
}

cleanup()
{
    [ -d "$gadget" ] || return 0
    printf '\n' > "$gadget/UDC" 2>/dev/null || :
    bb rm -f "$gadget/configs/c.1/acm.GS0" "$gadget/configs/c.1/ecm.usb0"
    if [ -d "$gadget/functions/ecm.usb0" ]; then bb rmdir "$gadget/functions/ecm.usb0" || :; fi
    bb rmdir "$gadget/configs/c.1" "$gadget/functions/acm.GS0" \
        "$gadget/strings/0x409" "$gadget" 2>/dev/null || :
}

if [ "$mode" = cleanup ]; then cleanup; exit 0; fi
case "$mode" in
    preflight|keep|ecm|netkeep) ;;
    *) exit 2 ;;
esac
/usr/lib/systemd/systemd --version >/dev/null 2>&1 || exit 18
bb mknod -m 600 /dev/kmsg c 1 11 2>/dev/null || :
sys_udc="/sys/class/udc/$udc"
controller_role="/sys/class/usb_role/$controller-role-switch/role"
module_source=/android/marble-initrd/usb-modules
release=$(bb uname -r)
trace "udc=$udc"
if [ ! -d "$sys_udc" ] && [ -s "$module_source/modules.dep" ]; then
    bb mkdir -p /lib/modules
    bb ln -s "$module_source" "/lib/modules/$release"
    while IFS= read -r module; do
        if bb modprobe "$module"; then trace "module=$module|loaded"; else trace "module=$module|failed"; fi
    done < /android/marble-initrd/usb-modules.load
fi
if [ -w "$controller_role" ]; then
    IFS= read -r role < "$controller_role" || role=
    trace "role=$role"
    if [ "$role" = none ]; then printf 'device\n' > "$controller_role" || trace role-device-failed; fi
fi
for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -d "$sys_udc" ] && break
    bb sleep 1
done
if [ ! -d "$sys_udc" ]; then
    set -- "$udc"
    if [ "$controller" != "$udc" ]; then set -- "$controller" "$udc"; fi
    for name do
        device="/sys/bus/platform/devices/$name"
        if [ ! -d "$device" ]; then
            trace "device=$name|present=0"
            continue
        fi
        driver=$(bb readlink "$device/driver" 2>/dev/null) || driver=none
        waiting=$(bb cat "$device/waiting_for_supplier" 2>/dev/null) || waiting=unknown
        trace "device=$name|driver=${driver##*/}|waiting_for_supplier=$waiting"
        for link in "$device"/supplier:*; do
            [ -L "$link/supplier" ] || continue
            provider=$(bb readlink -f "$link/supplier")
            driver=$(bb readlink "$provider/driver" 2>/dev/null) || driver=none
            trace "supplier=${provider##*/}|driver=${driver##*/}"
        done
    done
    bb mkdir -p /debug
    if bb mount -t debugfs debugfs /debug && [ -r /debug/devices_deferred ]; then
        while IFS= read -r line; do
            case "$line" in
                *a600000*|*regulator*|*repeater*|*glink*|*phy*|*eud*) trace "deferred=$line" ;;
            esac
        done < /debug/devices_deferred
    fi
    exit 30
fi
bb mkdir -p /config
bb mount -t configfs configfs /config || exit 31

id=$(bb cat /android/marble-initrd/usb-probe-id)
bb mkdir "$gadget" || exit 32
trap cleanup EXIT
printf '0x18d1\n' > "$gadget/idVendor" &&
    printf '0xd001\n' > "$gadget/idProduct" &&
    printf '0x02\n' > "$gadget/bDeviceClass" &&
    bb mkdir "$gadget/strings/0x409" "$gadget/configs/c.1" "$gadget/functions/acm.GS0" &&
    printf 'marble-usb-%s\n' "$id" > "$gadget/strings/0x409/serialnumber" &&
    printf 'Sailfish RAM probe\n' > "$gadget/strings/0x409/manufacturer" &&
    printf 'Marble USB witness\n' > "$gadget/strings/0x409/product" &&
    bb ln -s "$gadget/functions/acm.GS0" "$gadget/configs/c.1/acm.GS0" || exit 32
if [ "$mode" = ecm ] || [ "$mode" = netkeep ]; then
    printf '0xef\n' > "$gadget/bDeviceClass" &&
        printf '0x02\n' > "$gadget/bDeviceSubClass" &&
        printf '0x01\n' > "$gadget/bDeviceProtocol" &&
        bb mkdir "$gadget/functions/ecm.usb0" &&
        printf '02:00:00:4d:00:01\n' > "$gadget/functions/ecm.usb0/host_addr" &&
        printf '02:00:00:4d:00:02\n' > "$gadget/functions/ecm.usb0/dev_addr" &&
        bb ln -s "$gadget/functions/ecm.usb0" "$gadget/configs/c.1/ecm.usb0" || exit 32
fi
printf '%s\n' "$udc" > "$gadget/UDC" || exit 33

for _ in 1 2 3 4 5 6 7 8; do
    IFS= read -r state < "$sys_udc/state" || state=
    trace "state=$state"
    if [ "$state" = configured ]; then
        if [ "$mode" = ecm ] || [ "$mode" = netkeep ]; then
            IFS= read -r iface < "$gadget/functions/ecm.usb0/ifname" || exit 35
            bb sh /android/marble-initrd/usb-ecm-witness "$iface" "$id" "$mode" || exit 35
            if [ "$mode" = netkeep ]; then trap - EXIT; fi
            exit 0
        fi
        if [ "$mode" = keep ]; then trap - EXIT; else bb sleep 2; fi
        exit 0
    fi
    bb sleep 1
done
exit 34
